#!/usr/bin/env bash
# db-demo.sh: evidence for the roles and the password policy. Run as root on the PRIMARY:
#   sudo /usr/local/lib/campus-db/db-demo.sh | tee /tmp/db-demo.txt
#
# Logs in AS each role over TCP with its real password (temporary 0400 passfile)
# and shows one allowed and the DENIED actions:
#   app_rw: DML works; CREATE TABLE and DROP TABLE are denied (no DDL)
#   app_ro: SELECT works; INSERT is denied even in a READ WRITE transaction
# Then credcheck rejects weak passwords (variant: min 13, symbol NOT required).
set -uo pipefail
set -a
# shellcheck source=/dev/null
source /etc/campus-db/db.env
set +a

passfile=$(mktemp)
chmod 0400 "$passfile"
for r in admin app_rw app_ro; do
  printf '127.0.0.1:5432:%s:%s:%s\n' "$DB_NAME" "$r" "$(cat "/etc/campus-db/secrets/$r")" >> "$passfile"
done
trap 'rm -f "$passfile"' EXIT
as_role() { PGPASSFILE="$passfile" psql -X -v ON_ERROR_STOP=0 -h 127.0.0.1 -d "$DB_NAME" -U "$1"; }

echo "################ app_rw ################"
as_role app_rw <<'SQL'
SELECT current_user, inet_server_addr();
\echo '-- ALLOWED: INSERT + SELECT'
INSERT INTO items (title, description, created_at) VALUES ('Demo startup', 'role test', now()) RETURNING id, title;
\echo '-- DENIED: CREATE TABLE (app_rw has no DDL rights)'
CREATE TABLE hack (id int);
\echo '-- DENIED: DROP TABLE items (only the owner admin may)'
DROP TABLE items;
SQL

echo "################ app_ro ################"
as_role app_ro <<'SQL'
SELECT current_user;
\echo '-- ALLOWED: SELECT'
SELECT count(*) AS startups FROM items;
\echo '-- DENIED: INSERT (default read-only transaction)'
INSERT INTO items (title, description, created_at) VALUES ('x', 'x', now());
\echo '-- DENIED: INSERT even in an explicit READ WRITE transaction (no INSERT privilege)'
BEGIN READ WRITE;
INSERT INTO items (title, description, created_at) VALUES ('x', 'x', now());
ROLLBACK;
SQL

echo "################ password policy (credcheck) ################"
runuser -u postgres -- psql -X -v ON_ERROR_STOP=0 <<'SQL'
SET log_min_error_statement = panic;
SHOW credcheck.password_min_length;
SHOW credcheck.password_min_special;
\echo '-- REJECTED: 9 characters (min 13)'
CREATE ROLE pw_demo LOGIN PASSWORD 'Short1Abc';
\echo '-- REJECTED: 12 characters, one below the minimum'
CREATE ROLE pw_demo LOGIN PASSWORD 'Abcdefghij12';
\echo '-- REJECTED: no upper-case letter'
CREATE ROLE pw_demo LOGIN PASSWORD 'studentstartups2384';
\echo '-- ACCEPTED: 19 characters, upper/lower/digit, NO symbol (symbol not required)'
CREATE ROLE pw_demo LOGIN PASSWORD 'StudentStartups2384';
DROP ROLE IF EXISTS pw_demo;
SQL
