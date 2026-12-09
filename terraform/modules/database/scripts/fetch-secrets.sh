#!/usr/bin/env bash
# fetch-secrets.sh: reads the DB passwords from AWS Secrets Manager with the
# instance profile (LabInstanceProfile -> LabRole; no access keys on the server)
# and writes them to files readable only by the postgres user (mode 0400).
#
# Runs at first boot (bootstrap-db.sh) and at EVERY boot (db-secrets.service,
# before PostgreSQL). After a rotation, a reboot or a re-run picks up the new values.
#
#   /etc/campus-db/secrets/{admin,app_rw,app_ro,replicator}   0400 postgres
#   /var/lib/postgresql/.pgpass  (replicator line, used by the replica)  0400 postgres
set -euo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-db/db.env
set +a
umask 077

SECRETS_DIR=/etc/campus-db/secrets
install -d -m 0700 -o postgres -g postgres "$SECRETS_DIR"

declare -A SECRET_IDS=(
  [admin]="$SECRET_DB_ADMIN"
  [app_rw]="$SECRET_DB_APP_RW"
  [app_ro]="$SECRET_DB_APP_RO"
  [replicator]="$SECRET_DB_REPLICATOR"
)

for user in "${!SECRET_IDS[@]}"; do
  tmp=$(mktemp "$SECRETS_DIR/.${user}.XXXXXX")
  aws secretsmanager get-secret-value --secret-id "${SECRET_IDS[$user]}" \
    --query SecretString --output text > "$tmp"
  chown postgres:postgres "$tmp"
  chmod 0400 "$tmp"
  mv -f "$tmp" "$SECRETS_DIR/$user"
done

# libpq password file for streaming replication (replica -> primary).
# Host "*": still valid after a failover changes which node is the primary.
if mountpoint -q /var/lib/postgresql; then
  tmp=$(mktemp /var/lib/postgresql/.pgpass.XXXXXX)
  printf '*:5432:replication:replicator:%s\n' "$(cat "$SECRETS_DIR/replicator")" > "$tmp"
  chown postgres:postgres "$tmp"
  chmod 0400 "$tmp"
  mv -f "$tmp" /var/lib/postgresql/.pgpass
fi

echo "fetch-secrets: wrote ${#SECRET_IDS[@]} secrets to $SECRETS_DIR (0400 postgres)"
