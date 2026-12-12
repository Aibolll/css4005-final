#!/usr/bin/env bash
# deploy.sh <image-tag | full-image-uri> [git-sha]   (runs ON the k3s server, as root)
# Called by CI through SSM Run Command, or by the student in an SSM session.
#
#   1. manifests: s3://<bucket>/deploy/k8s/ (uploaded by Terraform / CI)
#   2. imagePullSecret refresh (ECR)
#   3. Secret campus-app-secrets created NOW from Secrets Manager (SECRET_KEY,
#      app_rw password) -> mounted as files, never in env, git or the image
#   4. render ${VARS} with envsubst (ConfigMap values come from Terraform via k3s.env)
#   5. kubectl apply, then `rollout status`; if the rollout fails -> automatic
#      `rollout undo` to the previous ReplicaSet and exit 1 (CI goes red)
set -euo pipefail
[[ $# -ge 1 ]] || { echo "usage: $0 <image-tag|image-uri> [git-sha]"; exit 2; }
set -a
# shellcheck source=/dev/null
source /etc/campus-k3s/k3s.env
set +a
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
LIB=/usr/local/lib/campus-k3s
TIMEOUT=${ROLLOUT_TIMEOUT:-300s}

if [[ "$1" == */* ]]; then IMAGE=$1; else IMAGE="${ECR_REPO_URL}:$1"; fi
GIT_SHA=${2:-${IMAGE##*:}}
export IMAGE GIT_SHA
echo "=== deploy $IMAGE (git $GIT_SHA) $(date -u +%FT%TZ) ==="

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
aws s3 cp "s3://${BUCKET}/deploy/k8s/" "$work/src/" --recursive --only-show-errors

"$LIB/ecr-pull-secret.sh"

# --- Secret from Secrets Manager (deploy time) ---------------------------------
umask 077
mkdir "$work/secret"
aws secretsmanager get-secret-value --region "$AWS_REGION" --secret-id "$SECRET_APP_KEY" \
  --query SecretString --output text > "$work/secret/secret_key"
aws secretsmanager get-secret-value --region "$AWS_REGION" --secret-id "$SECRET_DB_APP_RW" \
  --query SecretString --output text > "$work/secret/db_password"
# A changed secret changes this hash -> pod template annotation -> rolling restart.
SECRET_VERSION=$(cat "$work/secret/"* | sha256sum | cut -c1-16)
export SECRET_VERSION
# Rendered too: the namespace has a ${PREFIX} label and must exist before the Secret.
envsubst '${PREFIX}' < "$work/src/00-namespace.yaml" | kubectl apply -f -
kubectl -n "$NAMESPACE" create secret generic campus-app-secrets \
  --from-file=secret_key="$work/secret/secret_key" \
  --from-file=db_password="$work/secret/db_password" \
  --dry-run=client -o yaml | kubectl apply -f -
rm -rf "$work/secret"
umask 022

# --- render + apply --------------------------------------------------------------
VARS='${IMAGE} ${GIT_SHA} ${SECRET_VERSION} ${APP_NAME} ${APP_OWNER} ${BUCKET} ${DB_HOST} ${DB_NAME} ${AWS_REGION} ${HPA_CPU_TARGET} ${PASSWORD_MIN_LENGTH} ${PASSWORD_REQUIRE_SYMBOL} ${PRESIGN_EXPIRES_SECONDS} ${PREFIX}'
(cd "$work/src" && find . -name '*.yaml' -print) | while read -r f; do
  mkdir -p "$(dirname "$work/out/$f")"
  envsubst "$VARS" < "$work/src/$f" > "$work/out/$f"
done
kubectl apply -R -f "$work/out/"
kubectl -n "$NAMESPACE" annotate deployment/campus-app --overwrite \
  kubernetes.io/change-cause="deploy git=${GIT_SHA} image=${IMAGE##*/}"

if ! kubectl -n "$NAMESPACE" rollout status deployment/campus-app --timeout="$TIMEOUT"; then
  echo "!!! ROLLOUT FAILED -> automatic rollback to the previous revision"
  kubectl -n "$NAMESPACE" get pods -o wide || true
  kubectl -n "$NAMESPACE" rollout undo deployment/campus-app || echo "(no previous revision: first deploy)"
  kubectl -n "$NAMESPACE" rollout status deployment/campus-app --timeout="$TIMEOUT" || true
  kubectl -n "$NAMESPACE" rollout history deployment/campus-app || true
  exit 1
fi
kubectl -n "$NAMESPACE" rollout history deployment/campus-app | tail -n 5
kubectl -n "$NAMESPACE" get pods -o wide -L topology.kubernetes.io/zone
echo "=== deploy OK: $IMAGE ==="
