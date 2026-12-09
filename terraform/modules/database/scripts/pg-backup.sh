#!/usr/bin/env bash
# pg-backup.sh: logical backup (pg_dump, custom format) streamed straight to S3.
# Runs as the postgres OS user from pg-backup.timer every BACKUP_INTERVAL_MIN
# (15 min = variant RPO). Does nothing on the replica, so after a failover the new
# primary starts taking backups by itself.
#
#   s3://<bucket>/backups/<db>/<db>-<UTC timestamp>.dump
# Retention: S3 lifecycle deletes backups/ after RETENTION_DAYS (14) days.
# Encryption: bucket default SSE-KMS. Upload path: S3 gateway endpoint (not the NAT).
set -euo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-db/db.env
set +a

if [[ "$(psql -XtAc 'SELECT pg_is_in_recovery()')" == "t" ]]; then
  echo "pg-backup: this node is a replica, skipping"
  exit 0
fi

ts=$(date -u +%Y%m%dT%H%M%SZ)
key="backups/${DB_NAME}/${DB_NAME}-${ts}.dump"
start=$(date +%s)
pg_dump -Fc -d "$DB_NAME" | aws s3 cp - "s3://${BUCKET}/${key}" --only-show-errors
size=$(aws s3api head-object --bucket "$BUCKET" --key "$key" --query ContentLength --output text)
echo "pg-backup: OK s3://${BUCKET}/${key} size=${size}B took=$(( $(date +%s) - start ))s"
