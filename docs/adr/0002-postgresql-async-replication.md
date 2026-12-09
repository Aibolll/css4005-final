# ADR-002: Self-hosted PostgreSQL 17 on Ubuntu 24.04, async streaming replication, manual failover

- Status: accepted
- Date: 2026-12-09
- Project: ci-aibol-amantai-2384

## Context

The variant requires a self-hosted PostgreSQL database (no RDS, not in Kubernetes) with a primary and a
replica in different zones, **RPO 15 min** and **RTO 30 min**. It must also enforce a password policy
**inside the database**: minimum length 13, symbol not required. The stock `passwordcheck` module cannot be
configured: its minimum length is hard-coded to 8. The budget is $15, so we use small t3.small nodes.

## Decision

- **OS: Ubuntu 24.04 LTS** (Canonical's official AMI).
  - The PGDG apt repository ships PostgreSQL 17 and `postgresql-17-credcheck` as ready packages.
  - The SSM agent is preinstalled (no SSH needed).
  - `unattended-upgrades` applies OS security fixes automatically.
  - LTS support lasts until 2029.
- **PostgreSQL 17** from PGDG.
  - Stable for over two years, supported until Nov 2029.
  - All extensions we need are packaged for it.
  - 18 is newer, but packages of extensions for it lag behind.
- **credcheck** in `shared_preload_libraries`. It is configurable:
  - `password_min_length = 13`;
  - `password_min_special = 0`;
  - upper, lower and digit = 1, matching the app checker;
  - `encrypted_password_allowed = off`, so a client cannot bypass the check by sending a pre-hashed password.
- **Asynchronous streaming replication** with a physical replication slot. The primary is in us-east-1a
  (10.204.20.10), the replica in us-east-1b (10.204.21.10). The slot is capped by
  `max_slot_wal_keep_size = 2GB`, so a dead replica cannot fill the primary's disk.
- **Manual failover** with `failover.sh` (`pg_promote`). The script refuses to promote while the old primary
  still answers, to avoid split brain.

## Alternatives considered

| Option | Why not |
|---|---|
| Amazon Linux 2023 | PostgreSQL 15/16 only from the AL repo; credcheck would have to be compiled; PGDG does not officially support AL2023 |
| `passwordcheck` (built in) | minimum length fixed at 8, cannot express "13" |
| Password policy only in the app | the assignment requires enforcement in the DB |
| Synchronous replication | every commit waits for the other AZ; if the replica dies, writes stop (with one replica), so availability gets worse |
| Patroni / repmgr (automatic failover) | needs a consensus store (etcd) = more VMs, over the lab's instance and budget limits |
| RDS Multi-AZ | forbidden by the assignment; compared in REPORT section 7 |

## Consequences

- Failover data loss = replication lag at the moment of failure. Normally this is under a second; it is measured
  by `failover.sh` (`last_replayed_tx_age`). This is well inside the RPO.
- Failover needs a human or a script. RTO = detection + `failover.sh` (seconds) + repointing the app's DB_HOST.
  The target is under 30 min, and the drill measures it.
- After failover the old primary must be rebuilt as a replica. In the lab: `terraform destroy/apply`.
  In production: `pg_rewind`.
- We own the patching: OS automatically (unattended-upgrades); PostgreSQL minor versions manually and rolling
  (replica first, then failover).
