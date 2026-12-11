#!/usr/bin/env bash
# k8s-metrics.sh (ON the k3s server, every minute from k8s-metrics.timer).
#  1. Publishes cluster metrics to CloudWatch (namespace CampusPlatform,
#     dimension Project): NodesReady, AppPodsReady, AppPodRestarts,
#     HpaCurrentReplicas, HpaDesiredReplicas, HpaCpuUtilization.
#  2. Removes k8s Node objects of agents that the ASG has TERMINATED (scale-in,
#     replacement). Stopped instances (lab session end) are kept: they come back.
set -euo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-k3s/k3s.env
set +a
export KUBECONFIG=/etc/rancher/k3s/k3s.yaml
NS=${NAMESPACE:-campus}

nodes=$(kubectl get nodes -o json)
ready=$(jq '[.items[] | select(any(.status.conditions[]; .type=="Ready" and .status=="True"))] | length' <<<"$nodes")

pods=$(kubectl -n "$NS" get pods -l app=campus-app -o json)
pods_ready=$(jq '[.items[] | select(.metadata.deletionTimestamp == null) | select(any(.status.conditions[]?; .type=="Ready" and .status=="True"))] | length' <<<"$pods")
restarts=$(jq '[.items[].status.containerStatuses[]?.restartCount] | add // 0' <<<"$pods")

hpa=$(kubectl -n "$NS" get hpa campus-app -o json 2>/dev/null || echo '{}')
hpa_cur=$(jq '.status.currentReplicas // 0' <<<"$hpa")
hpa_des=$(jq '.status.desiredReplicas // 0' <<<"$hpa")
hpa_cpu=$(jq '[.status.currentMetrics[]? | select(.type=="Resource") | .resource.current.averageUtilization] | first // 0' <<<"$hpa")

d="Dimensions=[{Name=Project,Value=${PREFIX}}]"
aws cloudwatch put-metric-data --region "$AWS_REGION" --namespace CampusPlatform --metric-data \
  "MetricName=NodesReady,Value=${ready},Unit=Count,${d}" \
  "MetricName=AppPodsReady,Value=${pods_ready},Unit=Count,${d}" \
  "MetricName=AppPodRestarts,Value=${restarts},Unit=Count,${d}" \
  "MetricName=HpaCurrentReplicas,Value=${hpa_cur},Unit=Count,${d}" \
  "MetricName=HpaDesiredReplicas,Value=${hpa_des},Unit=Count,${d}" \
  "MetricName=HpaCpuUtilization,Value=${hpa_cpu},Unit=Percent,${d}"

# --- node cleanup: NotReady agents whose instance is terminated / gone ----------
jq -r '.items[]
  | select(.metadata.labels["campus.io/instance-id"] != null)
  | select(all(.status.conditions[]; .type!="Ready" or .status!="True"))
  | "\(.metadata.name) \(.metadata.labels["campus.io/instance-id"])"' <<<"$nodes" |
while read -r node iid; do
  state=$(aws ec2 describe-instances --region "$AWS_REGION" --instance-ids "$iid" \
    --query 'Reservations[0].Instances[0].State.Name' --output text 2>/dev/null || echo not-found)
  case "$state" in
    terminated|shutting-down|not-found|None)
      echo "deleting node $node (instance $iid is $state)"
      kubectl delete node "$node" --wait=false ;;
    *) : ;; # stopped/stopping/pending/running: keep
  esac
done
echo "metrics: nodes_ready=$ready pods_ready=$pods_ready restarts=$restarts hpa=$hpa_cur/$hpa_des cpu=${hpa_cpu}%"
