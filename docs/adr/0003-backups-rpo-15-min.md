# ADR-003: Backups for RPO 15 min: replica + pg_dump to S3 + script-driven EBS snapshots

- Status: accepted
- Date: 2026-12-09
- Project: ci-aibol-amantai-2384

## Context

Variant: **RPO 15 min**, **RTO 30 min**, **retention 14 days**. AWS Data Lifecycle Manager (DLM) cannot
schedule snapshots more often than **once per hour**, and it needs its own IAM service role, which Learner Lab
cannot create.

## Decision

Three layers, each against a different failure:

| Layer | Frequency | Protects against | Data loss |
|---|---|---|---|
| Streaming replica in the other AZ | continuous | loss of the primary VM / AZ | replication lag (seconds) |
| `pg_dump -Fc` → `s3://…/backups/campus/` (`pg-backup.timer`) | every **15 min** | bad DELETE, corruption, loss of both nodes | ≤ 15 min |
| EBS snapshot of the data disk (`ebs-snapshot.timer`, script with LabRole) | every **15 min** | loss of the data disk, fast whole-disk restore | ≤ 15 min |

- Both timers run on both nodes, but act only where `pg_is_in_recovery() = false`. After a failover, backups
  continue automatically on the new primary.
- Retention of 14 days: an S3 lifecycle rule on `backups/` (plus noncurrent versions after 14 d), and
  `ebs-snapshot.sh` deletes its own snapshots older than 14 d.
- Restore is proven by `restore-test.sh`. It takes the newest dump, restores it into a fresh database and compares
  rows, timed against the 30-minute RTO.

## Alternatives considered

- **DLM**: hourly at best (does not meet 15 min), needs an IAM role (blocked in the lab).
- **WAL archiving to S3 (`archive_command`, or wal-g/pgBackRest) + PITR**: RPO about 1 min and point-in-time
  recovery. This is the production choice, but it adds a base-backup schedule, a tool to operate, and WAL
  storage that grows even when idle. Documented as the next step.
- **AWS Backup**: needs a service role too, and its minimum frequency is 1 hour.

## Consequences

- Worst case loss of both nodes: ≤ 15 min of data (the last dump or snapshot). Normal failover: seconds.
- Snapshots are created outside Terraform, so `terraform destroy` does not delete them.
  `scripts/cleanup-db-snapshots.sh --delete` is part of the teardown.
- pg_dump every 15 min is cheap at our data size. For a large database we would switch to WAL archiving.
