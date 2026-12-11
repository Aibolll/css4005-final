#!/usr/bin/env bash
# ecr-pull-secret.sh (server, every 6 h + at deploy): refresh the imagePullSecret
# "ecr-pull" in the app namespace. ECR login tokens expire after 12 h. The token
# is obtained with LabRole (ECR read-only) and piped to kubectl on stdin, so it
# never appears in a process list, file or log.
set -euo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-k3s/k3s.env
set +a
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
REGISTRY=${ECR_REPO_URL%%/*}

kubectl get namespace "$NAMESPACE" >/dev/null 2>&1 || kubectl create namespace "$NAMESPACE"
auth=$(aws ecr get-login-password --region "$AWS_REGION" | sed 's/^/AWS:/' | tr -d '\n' | base64 -w0)
jq -n --arg ns "$NAMESPACE" --arg reg "$REGISTRY" --arg auth "$auth" '{
  apiVersion: "v1", kind: "Secret", type: "kubernetes.io/dockerconfigjson",
  metadata: {name: "ecr-pull", namespace: $ns},
  data: {".dockerconfigjson": ({auths: {($reg): {auth: $auth}}} | tojson | @base64)}
}' | kubectl apply -f -
echo "ecr-pull secret refreshed for $REGISTRY"
