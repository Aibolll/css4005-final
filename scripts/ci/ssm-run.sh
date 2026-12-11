#!/usr/bin/env bash
# ssm-run.sh "<shell command>" [timeout-seconds]
# Runs a command on the k3s server through SSM Run Command (no SSH, no public
# k8s API), waits for it, prints its output and exits with its status.
# Needs: AWS credentials in env, PREFIX, AWS_REGION. Used by CI (deploy,
# rollback) and usable from the student's laptop.
set -euo pipefail
cmd=${1:?usage: ssm-run.sh "<command>" [timeout-seconds]}
timeout=${2:-600}
: "${PREFIX:?PREFIX not set}" "${AWS_REGION:?AWS_REGION not set}"

server=$(aws ec2 describe-instances --region "$AWS_REGION" \
  --filters "Name=tag:Name,Values=${PREFIX}-k3s-server" "Name=instance-state-name,Values=running" \
  --query 'Reservations[0].Instances[0].InstanceId' --output text)
[[ "$server" == i-* ]] || { echo "FATAL: no running ${PREFIX}-k3s-server (lab session stopped or platform destroyed?)" >&2; exit 1; }

params=$(jq -nc --arg c "$cmd" --arg t "$timeout" '{commands: [$c], executionTimeout: [$t]}')
id=$(aws ssm send-command --region "$AWS_REGION" --instance-ids "$server" \
  --document-name AWS-RunShellScript --comment "${PREFIX} ci" \
  --parameters "$params" --timeout-seconds 60 \
  --query Command.CommandId --output text)
echo "SSM command $id on $server: $cmd"

status=Pending
deadline=$(( $(date +%s) + timeout + 60 ))
while (( $(date +%s) < deadline )); do
  sleep 10
  status=$(aws ssm get-command-invocation --region "$AWS_REGION" --command-id "$id" \
    --instance-id "$server" --query Status --output text 2>/dev/null || echo Pending)
  case "$status" in Pending|InProgress|Delayed) continue ;; *) break ;; esac
done

aws ssm get-command-invocation --region "$AWS_REGION" --command-id "$id" --instance-id "$server" \
  --query '[StandardOutputContent, StandardErrorContent]' --output text || true
echo "SSM status: $status"
[[ "$status" == Success ]]
