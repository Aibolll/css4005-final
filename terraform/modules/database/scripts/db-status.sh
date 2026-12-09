#!/usr/bin/env bash
# db-status.sh: one-page status for evidence. Run as root on either node:
#   sudo /usr/local/lib/campus-db/db-status.sh
set -uo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-db/db.env
set +a
pg() { runuser -u postgres -- "$@"; }

echo "== host: $(hostname) $(date -u +%FT%TZ)"
echo "== role: in_recovery=$(pg psql -XtAc 'SELECT pg_is_in_recovery()') (t = replica, f = primary)"
pg psql -XtAc 'SELECT version()'
echo "== data disk (separate EBS volume)"; lsblk -o NAME,SIZE,MOUNTPOINT,FSTYPE; df -h /var/lib/postgresql
echo "== services"; systemctl --no-pager --lines=0 status "postgresql@${PG_VERSION}-main" db-secrets.service
systemctl list-timers --no-pager pg-backup.timer ebs-snapshot.timer
echo "== listening ports"; ss -tulpn
echo "== secret files (expect -r-------- postgres)"; ls -l /etc/campus-db/secrets/
echo "== replication (on the primary)"
pg psql -X -c "SELECT application_name, client_addr, state, sync_state, write_lag, replay_lag FROM pg_stat_replication;"
pg psql -X -c "SELECT slot_name, active, restart_lsn FROM pg_replication_slots;"
echo "== replication (on the replica)"
pg psql -X -c "SELECT status, sender_host, now() - pg_last_xact_replay_timestamp() AS replay_age FROM pg_stat_wal_receiver;"
echo "== roles"
pg psql -X -c "SELECT rolname, rolsuper, rolcreaterole, rolreplication, rolconnlimit FROM pg_roles WHERE rolname IN ('admin','app_rw','app_ro','replicator');"
echo "== last backups"; journalctl -u pg-backup.service -n 5 --no-pager -o cat
aws s3 ls "s3://${BUCKET}/backups/${DB_NAME}/" | tail -n 5
