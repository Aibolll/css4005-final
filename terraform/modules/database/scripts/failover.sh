#!/usr/bin/env bash
# failover.sh: promotes the REPLICA to primary. Run as root on the replica
# through SSM Session Manager:
#   sudo /usr/local/lib/campus-db/failover.sh          # refuses if the primary still answers
#   sudo /usr/local/lib/campus-db/failover.sh --force  # promote anyway (drill only!)
#
# Drill (REPORT section 7): stop the primary EC2 instance, run this script, point the
# app's DB_HOST to the IP it prints, and measure from "primary stopped" to "app ready".
#
# Guard against split brain: two primaries accepting writes. If the old primary
# comes back, it must NOT be started as a primary again: rebuild it as a replica
# (lab: terraform destroy/apply; production: pg_rewind + standby.signal).
set -euo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-db/db.env
set +a
LOG_DIR=/var/log/campus-db
install -d -m 0750 "$LOG_DIR"
LOG="$LOG_DIR/failover-$(date -u +%Y%m%dT%H%M%SZ).log"
exec > >(tee -a "$LOG") 2>&1
pg() { runuser -u postgres -- "$@"; }
now_ms() { date +%s%3N; }

echo "=== failover ${PREFIX} $(date -u +%FT%TZ) ==="
[[ "$(pg psql -XtAc 'SELECT pg_is_in_recovery()')" == "t" ]] || { echo "this node is already a primary"; exit 1; }

if pg pg_isready -q -h "$PRIMARY_IP" -p 5432 -t 3 && [[ "${1:-}" != "--force" ]]; then
  echo "REFUSED: the primary ${PRIMARY_IP} still accepts connections (split-brain risk)."
  echo "Stop it first (aws ec2 stop-instances ...) or use --force for a drill."
  exit 2
fi

echo "[1] replica state before promotion (data loss = WAL not replayed yet):"
pg psql -X -c "SELECT pg_last_wal_receive_lsn() AS received, pg_last_wal_replay_lsn() AS replayed,
  now() - pg_last_xact_replay_timestamp() AS last_replayed_tx_age;"

t0=$(now_ms)
pg psql -XtAc "SELECT pg_promote(wait => true, wait_seconds => 60)"
until [[ "$(pg psql -XtAc 'SELECT pg_is_in_recovery()')" == "f" ]]; do sleep 0.5; done
t1=$(now_ms)
echo "[2] promoted in $((t1 - t0)) ms; this node now accepts writes"

token=$(curl -fsS -X PUT http://169.254.169.254/latest/api/token -H "X-aws-ec2-metadata-token-ttl-seconds: 60")
md() { curl -fsS -H "X-aws-ec2-metadata-token: $token" "http://169.254.169.254/latest/meta-data/$1"; }
instance_id=$(md instance-id)
my_ip=$(md local-ipv4)
aws ec2 create-tags --resources "$instance_id" --tags Key=DbRole,Value=primary
echo "[3] tagged $instance_id DbRole=primary; backup/snapshot timers now act on this node"

pg psql -X -d "$DB_NAME" -c "SELECT count(*) AS items_after_failover FROM items;"
echo "[4] NEW PRIMARY: ${my_ip}:5432. Point the app at it, e.g.:"
echo "    kubectl -n <ns> patch configmap <app-config> -p '{\"data\":{\"DB_HOST\":\"${my_ip}\"}}'"
echo "    kubectl -n <ns> rollout restart deployment/<app> && kubectl -n <ns> rollout status deployment/<app>"
echo "log saved to $LOG"
