#!/usr/bin/env bash
# restore-test.sh: restore test measured against the RTO (variant: 30 min).
# Run as root on the PRIMARY through SSM Session Manager:
#   sudo /usr/local/lib/campus-db/restore-test.sh [--keep]
#
# 1. downloads the NEWEST logical backup from s3://<bucket>/backups/<db>/
# 2. restores it into a FRESH database <db>_restore_test
# 3. compares row counts and the newest row with the live database
# 4. prints the total time, and PASS/FAIL against RTO_MINUTES
# The test database is dropped at the end, unless --keep is given.
set -euo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-db/db.env
set +a

TARGET="${DB_NAME}_restore_test"
LOG_DIR=/var/log/campus-db
install -d -m 0750 "$LOG_DIR"
LOG="$LOG_DIR/restore-test-$(date -u +%Y%m%dT%H%M%SZ).log"
exec > >(tee -a "$LOG") 2>&1
pg() { runuser -u postgres -- "$@"; }

echo "=== restore test ${PREFIX} $(date -u +%FT%TZ) (RTO ${RTO_MINUTES} min) ==="
[[ "$(pg psql -XtAc 'SELECT pg_is_in_recovery()')" == "f" ]] || { echo "run this on the primary"; exit 1; }

t0=$(date +%s)
latest=$(aws s3 ls "s3://${BUCKET}/backups/${DB_NAME}/" | awk '{print $4}' | grep '\.dump$' | sort | tail -n 1)
[[ -n "$latest" ]] || { echo "no backups found"; exit 1; }
dump=$(mktemp /tmp/restore.XXXXXX.dump)
aws s3 cp "s3://${BUCKET}/backups/${DB_NAME}/${latest}" "$dump" --only-show-errors
chown postgres "$dump"
t1=$(date +%s)
echo "[1] downloaded ${latest} ($(stat -c %s "$dump") B) in $((t1 - t0)) s"

pg dropdb --if-exists "$TARGET"
pg createdb -O admin "$TARGET"
pg pg_restore --exit-on-error -d "$TARGET" "$dump"
t2=$(date +%s)
echo "[2] restored into fresh database ${TARGET} in $((t2 - t1)) s"

live=$(pg psql -XtAc "SELECT count(*) FROM items" -d "$DB_NAME")
restored=$(pg psql -XtAc "SELECT count(*) FROM items" -d "$TARGET")
newest=$(pg psql -XtAc "SELECT id || ' | ' || title || ' | ' || created_at FROM items ORDER BY id DESC LIMIT 1" -d "$TARGET")
echo "[3] items: live=${live} restored=${restored} (live may be higher: rows written after the backup)"
echo "    newest restored row: ${newest:-<empty table>}"

t3=$(date +%s)
total=$((t3 - t0))
echo "[4] TOTAL restore time: ${total} s = $((total / 60)) min $((total % 60)) s (RTO ${RTO_MINUTES} min = $((RTO_MINUTES * 60)) s)"
if (( total < RTO_MINUTES * 60 )) && (( restored > 0 || live == 0 )); then
  echo "RESULT: PASS (restore finished within the RTO)"
else
  echo "RESULT: FAIL"
fi

rm -f "$dump"
[[ "${1:-}" == "--keep" ]] || pg dropdb "$TARGET"
echo "log saved to $LOG"
