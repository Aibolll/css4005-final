#!/usr/bin/env bash
# bootstrap-db.sh: runs ONCE, at the first boot of a DB node (called from user data).
# After that, systemd starts everything on every boot (Learner Lab stops and
# restarts instances between sessions).
#
# Steps:
#   1. read my role (DbRole tag) and IP from instance metadata (IMDSv2)
#   2. PGDG apt repo, PostgreSQL + credcheck; no default cluster on the root disk
#   3. format (first time only) and mount the separate encrypted EBS data disk
#      at /var/lib/postgresql
#   4. secrets from Secrets Manager -> files 0400 (fetch-secrets.sh, also at every boot)
#   5. primary: create the cluster, apply roles.sql (roles, DB, table, grants, slot)
#      replica: pg_basebackup from the primary, then stream (standby.signal)
#   6. systemd timers: pg_dump to S3 + EBS snapshot every BACKUP_INTERVAL_MIN,
#      db-metrics (replication lag, disk) to CloudWatch every minute
#   7. disable + mask ssh.socket / ssh.service (SSM only)
set -euo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-db/db.env
set +a

LIB=/usr/local/lib/campus-db
APT="apt-get -o DPkg::Lock::Timeout=600 -yq"
export DEBIAN_FRONTEND=noninteractive
log() { echo "[bootstrap $(date -u +%T)] $*"; }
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

INSTANCE_ID=$(imds instance-id)
DB_ROLE=$(imds tags/instance/DbRole)
MY_IP=$(imds local-ipv4)
log "instance=$INSTANCE_ID role=$DB_ROLE ip=$MY_IP pg=$PG_VERSION"

CONF_DIR=/etc/postgresql/$PG_VERSION/main
DATA_DIR=/var/lib/postgresql/$PG_VERSION/main
PG_UNIT="postgresql@${PG_VERSION}-main"

# --- 1. PGDG repository + postgresql-common (creates the postgres OS user) -----
retry 5 15 $APT install ca-certificates curl gnupg jq ssl-cert || die "apt-get install failed"
install -d /usr/share/postgresql-common/pgdg
retry 5 10 curl -fsSL --max-time 60 https://www.postgresql.org/media/keys/ACCC4CF8.asc -o /usr/share/postgresql-common/pgdg/apt.postgresql.org.asc || die "PGDG key download failed"
. /etc/os-release
echo "deb [signed-by=/usr/share/postgresql-common/pgdg/apt.postgresql.org.asc] https://apt.postgresql.org/pub/repos/apt ${VERSION_CODENAME}-pgdg main" \
  > /etc/apt/sources.list.d/pgdg.list
retry 5 15 $APT update || die "apt-get update failed"
retry 5 15 $APT install postgresql-common || die "apt-get install failed"
# We create the cluster ourselves, on the data disk, with our settings.
# Change ONLY this line: the rest of the Debian defaults (conf.d, include_dir,
# data_directory) must stay, or pg_createcluster creates no conf.d.
CC=/etc/postgresql-common/createcluster.conf
if grep -qE '^#?\s*create_main_cluster' "$CC"; then
  sed -i -E 's/^#?\s*create_main_cluster.*/create_main_cluster = false/' "$CC"
else
  echo "create_main_cluster = false" >> "$CC"
fi

# --- 2. Separate data disk (EBS gp3, KMS-encrypted) -----------------------------
# Find the volume tagged Role=pgdata that Terraform attached to this instance.
DEV=""
for _ in $(seq 1 60); do
  VOL_ID=$(aws ec2 describe-volumes \
    --filters "Name=attachment.instance-id,Values=$INSTANCE_ID" "Name=tag:Role,Values=pgdata" \
    --query 'Volumes[0].VolumeId' --output text 2>/dev/null || true)
  if [[ "$VOL_ID" == vol-* && -e "/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_${VOL_ID//-/}" ]]; then
    DEV="/dev/disk/by-id/nvme-Amazon_Elastic_Block_Store_${VOL_ID//-/}"
    break
  fi
  log "waiting for the data volume to be attached..."
  sleep 10
done
[[ -n "$DEV" ]] || { log "ERROR: data volume not attached"; exit 1; }

if ! blkid "$DEV" >/dev/null 2>&1; then
  log "formatting new data volume $VOL_ID"
  mkfs.ext4 -q -L pgdata "$DEV"
fi
UUID=$(blkid -s UUID -o value "$DEV")
install -d /var/lib/postgresql
grep -q "$UUID" /etc/fstab || echo "UUID=$UUID /var/lib/postgresql ext4 defaults,noatime,nofail 0 2" >> /etc/fstab
mountpoint -q /var/lib/postgresql || mount /var/lib/postgresql
chown postgres:postgres /var/lib/postgresql
chmod 0750 /var/lib/postgresql
log "data volume $VOL_ID mounted at /var/lib/postgresql"

# --- 3. PostgreSQL server + credcheck (password policy extension) ---------------
if ! retry 3 15 $APT install "postgresql-${PG_VERSION}" "postgresql-${PG_VERSION}-credcheck"; then
  log "credcheck package not available: building it from source (PGXS)"
  retry 5 15 $APT install "postgresql-${PG_VERSION}" "postgresql-server-dev-${PG_VERSION}" build-essential git || die "apt-get install (credcheck build deps) failed"
  rm -rf /tmp/credcheck
  git clone --depth 1 https://github.com/HexaCluster/credcheck.git /tmp/credcheck
  make -C /tmp/credcheck USE_PGXS=1
  make -C /tmp/credcheck USE_PGXS=1 install
fi

# --- 4. Secrets -> files (0400, owner postgres) ----------------------------------
install -m 0644 "$LIB/db-secrets.service" /etc/systemd/system/db-secrets.service
sed -i "s|postgresql@.service|${PG_UNIT}.service|" /etc/systemd/system/db-secrets.service
"$LIB/fetch-secrets.sh"

# --- 5. Cluster + configuration (same on both nodes: a replica can be promoted) ---
if [[ ! -d "$CONF_DIR" ]]; then
  pg_createcluster "$PG_VERSION" main -- --data-checksums --auth-local=peer --auth-host=scram-sha-256
fi
# Make sure our drop-in directory exists and is included (defensive: does not
# depend on the createcluster.conf defaults).
install -d -o postgres -g postgres -m 0755 "$CONF_DIR/conf.d"
grep -qE "^include_dir\s*=\s*'conf.d'" "$CONF_DIR/postgresql.conf" ||
  echo "include_dir = 'conf.d'" >> "$CONF_DIR/postgresql.conf"

cat > "$CONF_DIR/conf.d/90-platform.conf" <<EOF
# Managed by bootstrap-db.sh (ci platform). Do not edit by hand.
listen_addresses = 'localhost,${MY_IP}'
port = 5432
ssl = on
password_encryption = 'scram-sha-256'

# Password policy of the variant: min length ${PASSWORD_MIN_LENGTH}, symbols required: ${PASSWORD_MIN_SPECIAL}.
# The same rules as the app checker (/api/admin/check-password).
shared_preload_libraries = 'credcheck'
credcheck.password_min_length = ${PASSWORD_MIN_LENGTH}
credcheck.password_min_special = ${PASSWORD_MIN_SPECIAL}
credcheck.password_min_upper = 1
credcheck.password_min_lower = 1
credcheck.password_min_digit = 1
credcheck.encrypted_password_allowed = off

# Streaming replication (asynchronous, see ADR-002)
wal_level = replica
max_wal_senders = 5
max_replication_slots = 5
max_slot_wal_keep_size = '2GB'
hot_standby = on
wal_compression = on

# t3.small = 2 GB RAM
shared_buffers = '256MB'
effective_cache_size = '1GB'

# Logs (shipped to CloudWatch in the monitoring step)
log_connections = on
log_disconnections = on
log_line_prefix = '%m [%p] user=%u db=%d app=%a client=%h '
log_min_duration_statement = 500
EOF

# Client authentication: each line is a rule, first match wins.
{
  echo "# TYPE   DATABASE      USER                ADDRESS            METHOD"
  echo "local    all           postgres                               peer"
  echo "local    all           all                                    scram-sha-256"
  echo "host     all           all                 127.0.0.1/32       scram-sha-256"
  for cidr in $APP_CIDRS; do
    echo "hostssl  ${DB_NAME}        app_rw,app_ro       ${cidr}     scram-sha-256"
  done
  for cidr in $DB_CIDRS; do
    echo "hostssl  replication   replicator          ${cidr}     scram-sha-256"
  done
  echo "host     all           all                 0.0.0.0/0          reject"
} > "$CONF_DIR/pg_hba.conf"
chown postgres:postgres "$CONF_DIR/pg_hba.conf" "$CONF_DIR/conf.d/90-platform.conf"
chmod 0640 "$CONF_DIR/pg_hba.conf"

if [[ "$DB_ROLE" == "primary" ]]; then
  systemctl enable "$PG_UNIT"
  systemctl restart "$PG_UNIT"
  for _ in $(seq 1 30); do runuser -u postgres -- pg_isready -q && break; sleep 2; done
  log "applying roles.sql (roles, database, table, grants, replication slot)"
  runuser -u postgres -- psql -X -v ON_ERROR_STOP=1 -v db_name="$DB_NAME" -v slot="$REPLICATION_SLOT" -f "$LIB/roles.sql"
else
  log "replica: waiting for the primary $PRIMARY_IP and cloning it with pg_basebackup"
  systemctl stop "$PG_UNIT" || true
  cloned=false
  for attempt in $(seq 1 60); do
    if runuser -u postgres -- pg_isready -q -h "$PRIMARY_IP" -p 5432; then
      rm -rf "$DATA_DIR"
      install -d -o postgres -g postgres -m 0700 "$DATA_DIR"
      if runuser -u postgres -- env PGPASSFILE=/var/lib/postgresql/.pgpass \
        pg_basebackup -h "$PRIMARY_IP" -U replicator -D "$DATA_DIR" -X stream \
        -S "$REPLICATION_SLOT" --checkpoint=fast; then
        cloned=true
        break
      fi
    fi
    log "primary not ready yet (attempt $attempt/60), retry in 20 s"
    sleep 20
  done
  [[ "$cloned" == true ]] || { log "ERROR: could not clone the primary"; exit 1; }

  touch "$DATA_DIR/standby.signal"
  chown postgres:postgres "$DATA_DIR/standby.signal"
  cat > "$CONF_DIR/conf.d/91-standby.conf" <<EOF
# Replica of ${PRIMARY_IP}. Ignored after promotion (failover.sh).
primary_conninfo = 'host=${PRIMARY_IP} port=5432 user=replicator passfile=/var/lib/postgresql/.pgpass sslmode=require application_name=replica'
primary_slot_name = '${REPLICATION_SLOT}'
EOF
  chown postgres:postgres "$CONF_DIR/conf.d/91-standby.conf"
  systemctl enable "$PG_UNIT"
  systemctl start "$PG_UNIT"
fi

# --- 6. Backups: systemd timers (run on both nodes; the scripts act only on the primary) ---
for unit in pg-backup.service pg-backup.timer ebs-snapshot.service ebs-snapshot.timer db-metrics.service db-metrics.timer; do
  install -m 0644 "$LIB/$unit" "/etc/systemd/system/$unit"
done
sed -i "s|@INTERVAL@|${BACKUP_INTERVAL_MIN}|g" /etc/systemd/system/pg-backup.timer /etc/systemd/system/ebs-snapshot.timer
systemctl daemon-reload
systemctl enable db-secrets.service
systemctl enable --now pg-backup.timer ebs-snapshot.timer db-metrics.timer

# --- 7. Hardening: no SSH listener at all (access is SSM Session Manager only) ---
# Ubuntu 24.04 enables ssh.socket (socket activation on :22) by default. No SG/NACL
# rule allows 22 and there is no key pair, but an unused listener should be off.
systemctl disable --now ssh.socket ssh.service 2>/dev/null || true
systemctl mask ssh.socket ssh.service

install -d -m 0750 /var/log/campus-db
log "bootstrap finished: role=$DB_ROLE"
