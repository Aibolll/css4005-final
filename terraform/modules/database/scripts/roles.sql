-- roles.sql: run by bootstrap-db.sh on the PRIMARY as the postgres superuser.
-- Idempotent: safe to re-run (for example after a password rotation).
--
-- Roles:
--   admin      owns the database, the schema and the tables (migrations). NOT used by the app.
--   app_rw     the app's user: only SELECT/INSERT/UPDATE/DELETE, no DDL.
--   app_ro     read-only (reports, the replica); read-only transactions by default.
--   replicator streaming replication only.
--
-- Passwords are read by psql from the 0400 files written by fetch-secrets.sh
-- (backquote = shell command). They never appear in argv, env or this file.

\set ON_ERROR_STOP on
-- Never write statements that fail into the server log: they could contain a password.
SET log_min_error_statement = panic;
SET password_encryption = 'scram-sha-256';

\set admin_pw `cat /etc/campus-db/secrets/admin`
\set rw_pw    `cat /etc/campus-db/secrets/app_rw`
\set ro_pw    `cat /etc/campus-db/secrets/app_ro`
\set repl_pw  `cat /etc/campus-db/secrets/replicator`

-- 1. Roles (created without a password, then the password is set: works on re-runs).
--    credcheck checks every password below (min length 13, upper, lower, digit).
SELECT 'CREATE ROLE admin'      WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'admin')      \gexec
SELECT 'CREATE ROLE app_rw'     WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_rw')     \gexec
SELECT 'CREATE ROLE app_ro'     WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'app_ro')     \gexec
SELECT 'CREATE ROLE replicator' WHERE NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'replicator') \gexec

ALTER ROLE admin      WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION PASSWORD :'admin_pw';
ALTER ROLE app_rw     WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION CONNECTION LIMIT 50 PASSWORD :'rw_pw';
ALTER ROLE app_ro     WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION CONNECTION LIMIT 10 PASSWORD :'ro_pw';
ALTER ROLE replicator WITH LOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE REPLICATION   CONNECTION LIMIT 5  PASSWORD :'repl_pw';
ALTER ROLE app_ro SET default_transaction_read_only = on;

-- 2. Database owned by admin.
SELECT format('CREATE DATABASE %I OWNER admin', :'db_name')
WHERE NOT EXISTS (SELECT FROM pg_database WHERE datname = :'db_name') \gexec

-- credcheck: the checks work through shared_preload_libraries. The extension
-- (views + its pg_password_history table) lives in the maintenance DB "postgres",
-- never in the app database, so app roles can never see password history.
CREATE EXTENSION IF NOT EXISTS credcheck;

REVOKE ALL ON DATABASE :"db_name" FROM PUBLIC;
GRANT CONNECT ON DATABASE :"db_name" TO app_rw, app_ro;

\connect :"db_name"
SET log_min_error_statement = panic;

-- Not in the app database (see above). Also cleans up an older bootstrap version.
DROP EXTENSION IF EXISTS credcheck;

-- 3. Schema: only admin may create objects.
ALTER SCHEMA public OWNER TO admin;
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO app_rw, app_ro;

-- 4. The app's table, created by admin (same columns as app/db.py Item).
--    The app runs create_all() at startup: the table already exists, so app_rw
--    never needs CREATE. That is why app_rw can be DML-only.
SET ROLE admin;
CREATE TABLE IF NOT EXISTS public.items (
    id              SERIAL PRIMARY KEY,
    title           VARCHAR(200) NOT NULL,
    description     TEXT         NOT NULL,
    created_at      TIMESTAMP WITHOUT TIME ZONE NOT NULL,
    attachment_key  VARCHAR(300),
    attachment_name VARCHAR(200),
    attachment_type VARCHAR(100)
);
COMMENT ON TABLE public.items IS 'Student startups (variant theme)';

-- 5. Grants: explicitly on the app's objects, plus defaults for future admin tables.
GRANT SELECT, INSERT, UPDATE, DELETE ON public.items TO app_rw;
GRANT USAGE, SELECT ON SEQUENCE public.items_id_seq TO app_rw;
GRANT SELECT ON public.items TO app_ro;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO app_rw;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT ON SEQUENCES TO app_rw;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO app_ro;
RESET ROLE;

-- 6. Physical replication slot for the replica: the primary keeps the WAL the
--    replica still needs (capped by max_slot_wal_keep_size = 2GB).
SELECT pg_create_physical_replication_slot(:'slot')
WHERE NOT EXISTS (SELECT FROM pg_replication_slots WHERE slot_name = :'slot');

\echo 'roles.sql: done'
