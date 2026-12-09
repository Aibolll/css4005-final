#!/usr/bin/env bash
# cleanup-db-snapshots.sh: run from the laptop (Git Bash) with lab credentials.
#
# EBS snapshots are created by ebs-snapshot.sh on the DB node, NOT by Terraform,
# so `terraform destroy` does not delete them. Run this after the final
# destroy (teardown proof) or to free snapshot storage between sessions.
#   ./scripts/cleanup-db-snapshots.sh           # list only
#   ./scripts/cleanup-db-snapshots.sh --delete  # delete them
set -euo pipefail
PREFIX=ci-aibol-amantai-2384
REGION=${AWS_REGION:-us-east-1}

ids=$(aws ec2 describe-snapshots --region "$REGION" --owner-ids self \
  --filters "Name=tag:Project,Values=$PREFIX" "Name=tag:CreatedBy,Values=ebs-snapshot.sh" \
  --query 'Snapshots[].SnapshotId' --output text)
count=$(wc -w <<< "$ids")
echo "snapshots of $PREFIX: $count"
if [[ "${1:-}" == "--delete" ]]; then
  for id in $ids; do aws ec2 delete-snapshot --region "$REGION" --snapshot-id "$id" && echo "deleted $id"; done
fi
