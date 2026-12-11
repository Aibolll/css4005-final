#!/usr/bin/env bash
# bootstrap-k3s.sh: first boot of a k3s node (called from user data).
# After that systemd starts k3s on every boot (the lab stops/starts instances).
#
#   1. hardening: no SSH listener (SSM only)
#   2. join token: Secrets Manager -> /etc/campus-k3s/token (0400 root)
#   3. server: Traefik as NodePort ${NODE_PORT}, install k3s from the channel,
#              publish the exact version to S3, ECR pull-secret + metrics timers
#      agent:  wait for the server, install EXACTLY the server's version, join
#   The node labels itself topology.kubernetes.io/zone=<AZ> (no cloud provider in
#   k3s), which the Deployment's topologySpreadConstraints use.
set -euo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-k3s/k3s.env
set +a
LIB=/usr/local/lib/campus-k3s
log() { echo "[k3s-bootstrap $(date -u +%T)] $*"; }
die() { log "FATAL: $*"; exit 1; }
retry() {
  local tries=$1 pause=$2 i
  shift 2
  for i in $(seq 1 "$tries"); do
    "$@" && return 0
    log "retry $i/$tries failed: $*"
    sleep "$pause"
  done
  return 1
}

imds() {
  local token
  token=$(curl -fsS -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 300")
  curl -fsS -H "X-aws-ec2-metadata-token: $token" "http://169.254.169.254/latest/meta-data/$1"
}
AZ=$(imds placement/availability-zone)
MY_IP=$(imds local-ipv4)
IID=$(imds instance-id)
log "role=$ROLE instance=$IID ip=$MY_IP az=$AZ"

# --- 1. no SSH at all ----------------------------------------------------------
systemctl disable --now ssh.socket ssh.service 2>/dev/null || true
systemctl mask ssh.socket ssh.service

# --- 2. join token (never in user data) ---------------------------------------
umask 077
fetch_token() {
  aws secretsmanager get-secret-value --region "$AWS_REGION" --secret-id "$SECRET_K3S_TOKEN" \
    --query SecretString --output text > /etc/campus-k3s/token
}
retry 5 10 fetch_token || die "cannot read secret $SECRET_K3S_TOKEN (Secrets Manager / LabInstanceProfile?)"
chmod 0400 /etc/campus-k3s/token
umask 022

# The installer is downloaded once (with retries) and then run (with retries:
# it is idempotent and itself downloads the k3s binary from GitHub).
retry 5 15 curl -fsSL --max-time 60 https://get.k3s.io -o /tmp/k3s-install.sh ||
  die "cannot download the k3s installer (internet egress via NAT?)"

COMMON=(--node-ip "$MY_IP" --token-file /etc/campus-k3s/token
        --node-label "topology.kubernetes.io/zone=$AZ"
        --node-label "campus.io/instance-id=$IID")

if [[ "$ROLE" == "server" ]]; then
  # --- 3a. server -------------------------------------------------------------
  # Traefik (bundled with k3s) as a NodePort: the ALB forwards to $NODE_PORT on
  # every node. Forwarded headers are trusted only from the VPC (the ALB).
  install -d /var/lib/rancher/k3s/server/manifests
  cat > /var/lib/rancher/k3s/server/manifests/traefik-config.yaml <<YAML
apiVersion: helm.cattle.io/v1
kind: HelmChartConfig
metadata:
  name: traefik
  namespace: kube-system
spec:
  valuesContent: |-
    deployment:
      replicas: 2
    service:
      type: NodePort
    ports:
      web:
        nodePort: ${NODE_PORT}
        forwardedHeaders:
          trustedIPs: ["${VPC_CIDR}"]
      websecure:
        expose:
          default: false
    logs:
      access:
        enabled: true
        format: json
YAML

  # Taint NoSchedule (not NoExecute): app pods never land on the server; the k3s
  # add-ons that tolerate CriticalAddonsOnly may run here, all others go to agents.
  retry 3 30 env INSTALL_K3S_CHANNEL="$K3S_CHANNEL" sh /tmp/k3s-install.sh server "${COMMON[@]}" \
    --tls-san "$MY_IP" \
    --disable servicelb \
    --write-kubeconfig-mode 0600 \
    --secrets-encryption \
    --node-taint CriticalAddonsOnly=true:NoSchedule ||
    die "k3s server install failed (see journalctl -u k3s)"

  export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
  for i in $(seq 1 60); do
    kubectl get node "$(hostname)" 2>/dev/null | grep -q " Ready" && break
    [[ $i -eq 60 ]] && die "server node not Ready after 5 min"
    log "waiting for the server node to be Ready ($i/60)"; sleep 5
  done

  # Agents install exactly this version (an agent may never be newer than the server).
  k3s --version | awk 'NR==1{print $3}' > /tmp/k3s-version
  retry 5 10 aws s3 cp /tmp/k3s-version "s3://${BUCKET}/state/k3s-version" --only-show-errors ||
    die "cannot publish the k3s version to S3 (agents would never join)"
  log "k3s server $(cat /tmp/k3s-version) is up; version published to S3"

  # Timers: ECR pull secret (token lives 12 h), metrics/node cleanup (step 6).
  for unit in "$LIB"/*.service "$LIB"/*.timer; do
    [[ -e "$unit" ]] && install -m 0644 "$unit" /etc/systemd/system/
  done
  systemctl daemon-reload
  for t in "$LIB"/*.timer; do
    [[ -e "$t" ]] && systemctl enable --now "$(basename "$t")"
  done
  "$LIB/ecr-pull-secret.sh" || log "ecr-pull-secret failed (will retry from the timer)"
else
  # --- 3b. agent ----------------------------------------------------------------
  VERSION=""
  for i in $(seq 1 90); do
    VERSION=$(aws s3 cp "s3://${BUCKET}/state/k3s-version" - 2>/dev/null || true)
    if [[ -n "$VERSION" ]] && timeout 3 bash -c "</dev/tcp/${SERVER_IP}/6443" 2>/dev/null; then break; fi
    log "waiting for the k3s server ${SERVER_IP}:6443 ($i/90)"; sleep 20
  done
  [[ -n "$VERSION" ]] || die "server not ready after 30 min (no s3://${BUCKET}/state/k3s-version or ${SERVER_IP}:6443 closed)"
  retry 3 30 env INSTALL_K3S_VERSION="$VERSION" K3S_URL="https://${SERVER_IP}:6443" \
    sh /tmp/k3s-install.sh agent "${COMMON[@]}" ||
    die "k3s agent install/join failed (see journalctl -u k3s-agent)"
  log "k3s agent $VERSION joined ${SERVER_IP}"
fi
log "bootstrap finished: role=$ROLE"
