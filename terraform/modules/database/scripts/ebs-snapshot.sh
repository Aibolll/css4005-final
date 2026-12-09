#!/usr/bin/env bash
# ebs-snapshot.sh: EBS snapshot of the PostgreSQL DATA disk, then deletes old ones.
#
# Why a script and not Data Lifecycle Manager: DLM runs at most once per hour
# (our RPO is 15 min), and it needs its own IAM role, which Learner Lab cannot
# create. This script uses the instance profile (LabRole) instead.
#
# Runs as postgres from ebs-snapshot.timer every BACKUP_INTERVAL_MIN, only on
# the primary. A CHECKPOINT first flushes dirty pages, so the snapshot needs
# little WAL replay. The snapshot is crash-consistent: WAL is on the same disk.
# Snapshots older than RETENTION_DAYS (14) are deleted.
set -euo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-db/db.env
set +a

if [[ "$(psql -XtAc 'SELECT pg_is_in_recovery()')" == "t" ]]; then
  echo "ebs-snapshot: this node is a replica, skipping"
  exit 0
fi

token=$(curl -fsS -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
instance_id=$(curl -fsS -H "X-aws-ec2-metadata-token: $token" http://169.254.169.254/latest/meta-data/instance-id)

vol_id=$(aws ec2 describe-volumes \
  --filters "Name=attachment.instance-id,Values=$instance_id" "Name=tag:Role,Values=pgdata" \
  --query 'Volumes[0].VolumeId' --output text)
[[ "$vol_id" == vol-* ]] || { echo "ebs-snapshot: data volume not found"; exit 1; }

psql -XqtAc 'CHECKPOINT'

ts=$(date -u +%Y%m%dT%H%M%SZ)
snap_id=$(aws ec2 create-snapshot --volume-id "$vol_id" \
  --description "${PREFIX} pgdata ${DB_NAME} ${ts}" \
  --tag-specifications "ResourceType=snapshot,Tags=[{Key=Name,Value=${PREFIX}-pgdata-${ts}},{Key=Project,Value=${PREFIX}},{Key=CreatedBy,Value=ebs-snapshot.sh},{Key=RetentionDays,Value=${RETENTION_DAYS}}]" \
  --query SnapshotId --output text)
echo "ebs-snapshot: created $snap_id of $vol_id"

# Retention: delete this script's snapshots older than RETENTION_DAYS (of any volume:
# after destroy/apply the data volume ID changes).
cutoff=$(date -u -d "-${RETENTION_DAYS} days" +%s)
aws ec2 describe-snapshots --owner-ids self \
  --filters "Name=tag:Project,Values=${PREFIX}" "Name=tag:CreatedBy,Values=ebs-snapshot.sh" \
  --query 'Snapshots[].[SnapshotId,StartTime]' --output text |
  while read -r id started; do
    if [[ -n "$id" && $(date -u -d "$started" +%s) -lt $cutoff ]]; then
      aws ec2 delete-snapshot --snapshot-id "$id" && echo "ebs-snapshot: deleted old $id ($started)"
    fi
  done
