#!/usr/bin/env bash
# rollback.sh [revision]  (ON the k3s server): manual rollback.
#   no argument  -> previous revision;  rollback.sh 3 -> revision 3 of `rollout history`
# Images are immutable (git SHA tags), so a revision always means the same image.
set -euo pipefail
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
NS=campus
kubectl -n "$NS" rollout history deployment/campus-app
if [[ $# -ge 1 ]]; then
  kubectl -n "$NS" rollout undo deployment/campus-app --to-revision="$1"
else
  kubectl -n "$NS" rollout undo deployment/campus-app
fi
kubectl -n "$NS" rollout status deployment/campus-app --timeout=300s
kubectl -n "$NS" rollout history deployment/campus-app | tail -n 5
kubectl -n "$NS" get deployment campus-app -o jsonpath='{.spec.template.spec.containers[0].image}{"\n"}'
