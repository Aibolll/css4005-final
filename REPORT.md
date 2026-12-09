# CSS4005 Final Project Report: ci-aibol-amantai-2384

> Built from REPORT_TEMPLATE. Every claim links to a file in this repo or to an
> evidence item in `evidence/` (see EVIDENCE_TODO.md). Sections marked TODO are filled
> in as each module is finished.

## 0. Cover

| | |
|---|---|
| Student | Aibol Amantai, student ID: S23067378 |
| Course / stream | CSS4005: TODO (ENG-1 / ENG-2) |
| Track | AWS: AWS Academy Learner Lab |
| Region / zones | `us-east-1`, zones `us-east-1a`, `us-east-1b` |
| Repository | TODO: https://github.com/Aibolll/<repo> |
| Demo video (if torn down) | TODO |
| Submission date | TODO |

## 1. Variant applied

All values live in one file: [`terraform/terraform.tfvars`](terraform/terraform.tfvars). It contains no secrets.

| Field | My value | Where it is applied (file / screenshot) |
|---|---|---|
| theme | Student startups (items = startups) | `app_name`, `item_type` in tfvars → `APP_NAME` ConfigMap (TODO k8s step) |
| resource_prefix | `ci-aibol-amantai-2384` | `Name` of every resource (`${var.name_prefix}-…`), `Project` tag via provider `default_tags` ([providers.tf](terraform/providers.tf)); evidence net-03…net-08 |
| vpc_cidr | `10.204.0.0/16` | [modules/network/main.tf](terraform/modules/network/main.tf), 6 × /24 subnets (§3) |
| traffic_pattern | steady | TODO: ASG target tracking with a modest target, load test |
| rpo | 15 min | streaming replica + `pg-backup.timer` and `ebs-snapshot.timer` every 15 min (`backup_interval_minutes = var.rpo_minutes`, [main.tf](terraform/main.tf)); [ADR-003](docs/adr/0003-backups-rpo-15-min.md) |
| rto | 30 min | [restore-test.sh](terraform/modules/database/scripts/restore-test.sh) PASS/FAIL against 30 min; [failover.sh](terraform/modules/database/scripts/failover.sh) timing; TODO: measured values |
| monthly_budget_usd | 15 | [COST_LOG.md](COST_LOG.md); lab spend counter (Budgets unavailable) TODO |
| db_engine | postgresql | PostgreSQL 17 on EC2: primary 10.204.20.10 (1a) + replica 10.204.21.10 (1b) ([database/main.tf](terraform/modules/database/main.tf)) |
| clickhouse_required | no | not deployed (`clickhouse_required = false`) |
| cluster | k3s-on-autoscaled-vms | TODO: k3s server + agent ASG (min 2, max 4) |
| hpa_cpu_target | 50 | TODO: HPA manifest |
| password_min_length | 13 | DB: `credcheck.password_min_length = 13` ([bootstrap-db.sh](terraform/modules/database/scripts/bootstrap-db.sh)); app: `PASSWORD_MIN_LENGTH` default 13 ([security.py](app/security.py)); CI: [test_password_policy.py](tests/test_password_policy.py) |
| password_require_symbol | no | DB: `credcheck.password_min_special = 0`; app: `PASSWORD_REQUIRE_SYMBOL=false`; CI test; generated passwords have no symbols |
| alert_cpu_pct | 70 | TODO: CloudWatch alarm |
| alert_5xx_per_min | 10 | TODO: CloudWatch alarm |
| backup_retention_days | 14 | S3 lifecycle: `backups/` expire after 14 d, noncurrent versions after 14 d ([storage/main.tf](terraform/modules/storage/main.tf)); `ebs-snapshot.sh` deletes snapshots older than 14 d ([ebs-snapshot.sh](terraform/modules/database/scripts/ebs-snapshot.sh)) |

## 2. Architecture

### 2.1 Diagram
![Architecture](docs/architecture.png)

### 2.2 Shared responsibility
TODO

### 2.3 Architecture Decision Records (≥ 4)

| # | Decision | File |
|---|---|---|
| ADR-001 | One NAT Gateway for both AZs + free S3 gateway endpoint | [docs/adr/0001-single-nat-gateway.md](docs/adr/0001-single-nat-gateway.md) |
| ADR-002 | PostgreSQL 17 on Ubuntu 24.04, async streaming replication, credcheck, manual failover | [docs/adr/0002-postgresql-async-replication.md](docs/adr/0002-postgresql-async-replication.md) |
| ADR-003 | Backups for RPO 15 min: replica + pg_dump to S3 + script EBS snapshots (DLM is hourly and needs a role) | [docs/adr/0003-backups-rpo-15-min.md](docs/adr/0003-backups-rpo-15-min.md) |
| ADR-004 | Learner Lab: the S3 bucket is created by a script (`terraform_data`) because an SCP denies `s3:GetBucketObjectLockConfiguration`; all bucket settings stay Terraform resources | [docs/adr/0004-lab-s3-bucket-workaround.md](docs/adr/0004-lab-s3-bucket-workaround.md) |
| ADR-005 | TODO: k3s on an ASG, ingress path ALB → Traefik NodePort | |
| ADR-006 | TODO: TLS with a self-signed certificate imported to ACM | |

## 3. Networking

Code: [`terraform/modules/network/`](terraform/modules/network/): `main.tf` (VPC, subnets, IGW,
NAT, routes, S3 endpoint), `security_groups.tf`, `nacl.tf`.

### Subnet plan

`cidrsubnet(10.204.0.0/16, 8, N)`: tier base (public 0, app 10, db 20) + AZ index.

| Subnet (Name) | Tier | AZ | CIDR | Route table → default route |
|---|---|---|---|---|
| ci-aibol-amantai-2384-public-a | public (ALB, NAT) | us-east-1a | 10.204.0.0/24 | rt-public → Internet Gateway |
| ci-aibol-amantai-2384-public-b | public (ALB) | us-east-1b | 10.204.1.0/24 | rt-public → Internet Gateway |
| ci-aibol-amantai-2384-app-a | app (k3s) | us-east-1a | 10.204.10.0/24 | rt-private-a → NAT (public-a) |
| ci-aibol-amantai-2384-app-b | app (k3s) | us-east-1b | 10.204.11.0/24 | rt-private-b → NAT (public-a) |
| ci-aibol-amantai-2384-db-a | db (primary) | us-east-1a | 10.204.20.0/24 | rt-private-a → NAT (public-a) |
| ci-aibol-amantai-2384-db-b | db (replica) | us-east-1b | 10.204.21.0/24 | rt-private-b → NAT (public-a) |

`map_public_ip_on_launch = false` on every subnet. Private route tables also carry the S3
gateway endpoint route (S3 traffic bypasses the NAT). Evidence: net-04, net-05, net-09.

### Security groups (chained by reference)

`internet → [sg-alb] → [sg-app] → [sg-db]`. No port 22 anywhere: shell access goes through SSM Session Manager.

| SG | Direction | Source / destination | Port | Why |
|---|---|---|---|---|
| sg-alb | in | 0.0.0.0/0 | 80/tcp | public HTTP, redirected to HTTPS |
| sg-alb | in | 0.0.0.0/0 | 443/tcp | public HTTPS (**the only 0.0.0.0/0 inbound rules**) |
| sg-alb | out | sg-app | 30080/tcp | forward requests + `/readyz` health checks to the Traefik NodePort |
| sg-app | in | sg-alb | 30080/tcp | ingress traffic only from the ALB |
| sg-app | in | sg-app | 6443/tcp | k3s API (agents → server) |
| sg-app | in | sg-app | 10250/tcp | kubelet (metrics-server, logs, exec) |
| sg-app | in | sg-app | 8472/udp | flannel VXLAN pod network |
| sg-app | out | 0.0.0.0/0 | 443, 80/tcp | AWS APIs (ECR, SSM, Secrets Manager, CloudWatch), package mirrors, via NAT |
| sg-app | out | sg-db | 5432/tcp | app → PostgreSQL |
| sg-app | out | sg-app | all | node-to-node |
| sg-db | in | sg-app | 5432/tcp | PostgreSQL from the app tier only |
| sg-db | in / out | sg-db | 5432/tcp | streaming replication primary ↔ replica |
| sg-db | out | 0.0.0.0/0 | 443, 80/tcp | S3 backups, Secrets Manager, SSM, packages |

The VPC default SG is managed by Terraform with **no rules** (`aws_default_security_group`).
Evidence: net-06, net-07.

### Second layer: NACL on the db subnets

`ci-aibol-amantai-2384-nacl-db` ([nacl.tf](terraform/modules/network/nacl.tf)) is stateless and CIDR-based. It is
independent of the SGs, so a mistake in sg-db is still blocked at the subnet border.

| # | Dir | Action | Proto/port | CIDR | Why |
|---|---|---|---|---|---|
| 100, 101 | in | allow | tcp 5432 | app-a, app-b | app tier → DB |
| 110, 111 | in | allow | tcp 5432 | db-a, db-b | replication |
| 190 | in | **deny** | tcp 5432 | 0.0.0.0/0 | everything else, incl. public tier and internet |
| 200 | in | allow | tcp 32768-65535 | 0.0.0.0/0 | **replies** to connections the DB opened (NACL is stateless) |
| * | in | deny | all | 0.0.0.0/0 | default |
| 100 | out | allow | tcp 1024-65535 | 10.204.0.0/16 | replies to clients in the VPC |
| 110, 111 | out | allow | tcp 5432 | db-a, db-b | replica → primary |
| 120 | out | allow | tcp 443 | 0.0.0.0/0 | S3, Secrets Manager, SSM, CloudWatch |
| 130 | out | allow | tcp 80 | 0.0.0.0/0 | package mirrors |
| * | out | deny | all | 0.0.0.0/0 | default |

Evidence: net-08.

### DB unreachable test
TODO (after the database step): no public IP on DB nodes (net-11), Reachability Analyzer
IGW → DB:5432 and ALB → DB:5432 both *not reachable* (net-12, net-13), app node → DB:5432
succeeds (net-14).

## 4. Compute, Linux and the Kubernetes cluster

### DB nodes (done in step 3)
- **Launch template** `ci-aibol-amantai-2384-lt-db` ([database/main.tf](terraform/modules/database/main.tf)). One template serves both
  nodes; the role comes from the EC2 tag `DbRole`, read through IMDS (`instance_metadata_tags = enabled`).
- **Startup script**: [user-data.sh.tftpl](terraform/modules/database/templates/user-data.sh.tftpl) (about 1.4 KB gzipped) writes
  only non-secret settings, installs AWS CLI v2, downloads the scripts from `s3://…/scripts/db/` and runs
  [bootstrap-db.sh](terraform/modules/database/scripts/bootstrap-db.sh). The node comes up fully configured with no manual steps.
- **Hardening**:
  - IMDSv2 required, hop limit 1;
  - no public IP, no key pair, no port 22: access is through SSM Session Manager;
  - PostgreSQL runs as the `postgres` OS user (systemd `postgresql@17-main`);
  - backup and snapshot units run as `postgres` with `NoNewPrivileges`, `ProtectSystem=full` and `PrivateTmp`;
  - listens only on `localhost` and its private IP;
  - root and data disks encrypted with the CMK;
  - `unattended-upgrades` installs OS security fixes automatically.
- **Survives lab stop/start**: `postgresql@17-main`, `db-secrets.service` and both timers are `enabled`.
  The data disk is in `/etc/fstab` by UUID (`nofail`). Private IPs are fixed (.10), and nothing depends on a
  public IP.
- TODO evidence: `systemctl status`, `ss -tulpn` (db-status.sh).

### Kubernetes cluster
TODO

## 5. Load balancing and auto scaling
TODO

## 6. Storage

Code: [`terraform/modules/storage/main.tf`](terraform/modules/storage/main.tf).

| Setting | Value | Why |
|---|---|---|
| Bucket | `ci-aibol-amantai-2384-files` | one private bucket: `items/` = app attachments, `backups/` = pg_dump |
| Versioning | Enabled | an overwrite or delete can be undone |
| Encryption | SSE-KMS with `alias/ci-aibol-amantai-2384` + bucket key | encryption at rest with our CMK; the bucket key keeps KMS request cost near zero |
| Block Public Access | all 4 flags `true` | the bucket can never become public |
| Object ownership | `BucketOwnerEnforced` | ACLs disabled, access only through IAM and the bucket policy |
| Bucket policy | Deny `s3:*` if `aws:SecureTransport = false` | HTTPS only |
| Lifecycle 1 | whole bucket: noncurrent versions expire after **14 d**, incomplete multipart uploads aborted after 7 d | variant backup_retention_days |
| Lifecycle 2 | `items/` → `STANDARD_IA` after 30 d | cheaper class for rarely read files (30 d is the S3 minimum) |
| Lifecycle 3 | `backups/` expire after **14 d** | logical backup retention = variant |
| force_destroy | `true` (lab only) | we destroy every session; in production it is `false` |
| Bucket creation | `terraform_data` + [lab_bucket.py](terraform/modules/storage/scripts/lab_bucket.py) | **Learner Lab limitation**: see below |

> **Learner Lab limitation: SCP denies `s3:GetBucketObjectLockConfiguration`.** The lab's service control policy
> blocks this read, and `aws_s3_bucket` performs it on every refresh, so `apply` failed after creating the bucket
> (`evidence/s2-01-apply.txt`). The bucket itself is therefore created and deleted by a small AWS CLI script run from
> `terraform_data`. Every setting in this table is still a separate Terraform resource, applied and verified via the
> API (`evidence/st-01-bucket-settings.txt`, `evidence/st-02-lifecycle.json`). Side effect: IaC scanners skip most
> S3 bucket checks, because there is no `aws_s3_bucket` resource (§10). In a real account: `aws_s3_bucket` +
> `force_destroy`. Decision record: [ADR-004](docs/adr/0004-lab-s3-bucket-workaround.md).

TODO: lifecycle JSON from `aws s3api get-bucket-lifecycle-configuration`, a presigned URL that works and
then expires (the app change for presigned downloads comes later), DB data disk + snapshots (step 3).

## 7. Self-hosted database

Code: [`terraform/modules/database/`](terraform/modules/database/). Decisions: [ADR-002](docs/adr/0002-postgresql-async-replication.md),
[ADR-003](docs/adr/0003-backups-rpo-15-min.md).

### Engine, OS, placement
| | |
|---|---|
| OS | Ubuntu 24.04 LTS, official Canonical AMI (latest at apply; `ignore_changes` stops a new AMI from replacing a running DB) |
| Engine | PostgreSQL **17** from the PGDG apt repo (supported until 2029; credcheck is packaged for it) |
| Primary | `ci-aibol-amantai-2384-db-primary`, us-east-1a, 10.204.20.10, t3.small |
| Replica | `ci-aibol-amantai-2384-db-replica`, us-east-1b, 10.204.21.10, t3.small |
| Data disk | separate gp3 EBS volume `…-db-<role>-data` (10 GB, KMS), ext4, mounted at `/var/lib/postgresql`; OS on a separate 10 GB root disk |
| Replication | asynchronous streaming, physical slot `replica_slot` (`max_slot_wal_keep_size = 2GB`), TLS (`sslmode=require`), user `replicator` |
| Network | SG: 5432 only from sg-app and sg-db; NACL; `pg_hba.conf`: `hostssl` for app_rw/app_ro only from the app subnets, replication only from the db subnets, everything else `reject` |

TODO evidence: `pg_stat_replication` on the primary, `pg_stat_wal_receiver` + lag on the replica (db-status.sh).

### Roles ([roles.sql](terraform/modules/database/scripts/roles.sql))
| Role | Rights | Denied action shown ([db-demo.sh](terraform/modules/database/scripts/db-demo.sh)) |
|---|---|---|
| `admin` | owns database `campus`, schema `public` and table `items`; not used by the app | (owner) |
| `app_rw` | `SELECT, INSERT, UPDATE, DELETE` on tables, `USAGE` on sequences; **no DDL**; connection limit 50 | `CREATE TABLE hack` → *permission denied for schema public*; `DROP TABLE items` → *must be owner of table items* |
| `app_ro` | `SELECT` only; `default_transaction_read_only = on`; connection limit 10 | `INSERT` → *cannot execute INSERT in a read-only transaction*; in a `READ WRITE` transaction → *permission denied for table items* |
| `replicator` | `REPLICATION` only | n/a |

The template app runs `create_all()` at startup and would need `CREATE` on the schema. Here `admin` creates the
`items` table at bootstrap, and `create_all()` skips existing tables. So `app_rw` is DML-only, stricter than the
template's example script.

### Password policy (min 13, symbol not required)
- **DB**: the `credcheck` extension (`shared_preload_libraries`). Settings: `password_min_length = 13`,
  `password_min_special = 0`, upper/lower/digit ≥ 1, `encrypted_password_allowed = off`. The built-in
  `passwordcheck` cannot be used: its minimum length is hard-coded to 8.
- **App**: `/api/admin/check-password` uses `PASSWORD_MIN_LENGTH=13` and `PASSWORD_REQUIRE_SYMBOL=false`
  ([security.py](app/security.py)). A symbol is reported but not required.
- **CI**: the step *Password policy* runs [test_password_policy.py](tests/test_password_policy.py). It reads the
  variant from `terraform.tfvars`, checks the app defaults and the boundary cases (12 chars rejected, 13 accepted,
  no symbol accepted), and checks that the Terraform generator settings always produce compliant passwords.
- TODO evidence: db-demo.sh output: `Short1Abc` (9), `Abcdefghij12` (12) and `studentstartups2384` rejected;
  `StudentStartups2384` accepted.

### Backups and RPO 15 min
| Layer | Schedule | Where | Retention |
|---|---|---|---|
| Streaming replica (other AZ) | continuous | replica node | n/a |
| `pg_dump -Fc` ([pg-backup.sh](terraform/modules/database/scripts/pg-backup.sh)) | systemd timer `*:0/15` | `s3://ci-aibol-amantai-2384-files/backups/campus/` (SSE-KMS, via S3 endpoint) | S3 lifecycle 14 d |
| EBS snapshot of the data disk ([ebs-snapshot.sh](terraform/modules/database/scripts/ebs-snapshot.sh)) | systemd timer `*:0/15`, `CHECKPOINT` first | EBS snapshots tagged `Project`, `CreatedBy` | script deletes snapshots > 14 d |

Both timers run only on the current primary (`pg_is_in_recovery()`). DLM is not used: its minimum is 1 hour and
it needs an IAM role, which the lab forbids. Worst-case data loss: ≤ 15 min (both nodes lost). On failover:
replication lag.

### Restore test ([restore-test.sh](terraform/modules/database/scripts/restore-test.sh))
Newest dump from S3 → fresh database `campus_restore_test` → row count and newest row compared with the live DB
→ total time against RTO 30 min → PASS/FAIL. Log in `/var/log/campus-db/`. TODO: measured time.

### Failover drill ([failover.sh](terraform/modules/database/scripts/failover.sh))
1. Stop the primary instance (`aws ec2 stop-instances`), note t0.
2. On the replica: `failover.sh`. It refuses while the old primary still answers (split brain). It shows the
   replay lag (data loss), runs `pg_promote()` and times it, and re-tags the node `DbRole=primary`.
3. Point the app's `DB_HOST` to 10.204.21.10 (ConfigMap + rollout, k8s step) and note t1 when `/readyz` = 200.
4. RTO = t1 − t0 (target < 30 min); RPO = replay lag (seconds).
TODO: measured values. After the drill, the old primary is rebuilt as a replica (lab: destroy/apply;
production: `pg_rewind`).

### Self-hosted vs managed (RDS)
| | Self-hosted (this build) | RDS PostgreSQL Multi-AZ |
|---|---|---|
| Backups | own scripts: pg_dump + snapshots + retention | automated, PITR to the second, 1-35 days |
| Patching | us: OS (unattended-upgrades) + PG minor (manual, rolling) | AWS, in a maintenance window |
| Failover | manual `failover.sh` + repoint the app (minutes) | automatic DNS failover (~60-120 s) |
| Monitoring | own CloudWatch agent, dashboards and alarms | Enhanced Monitoring, Performance Insights built in |
| Password policy | credcheck, our config | no credcheck; IAM auth / own checks |
| Cost (24/7) | 2 × t3.small + 2 × 20 GB gp3 ≈ $34/month | db.t3.small Multi-AZ ≈ $50+/month + storage |
| Effort | high: we built and operate everything | low |

**Conclusion**: we would choose RDS for a real product with a small team: automated PITR, failover and patching
are worth the extra cost. Self-hosting makes sense for full control (extensions such as credcheck, OS tuning), for
cost at large scale, or, as here, to learn what a managed service does for you.

## 8. Identity and secrets
Code: [`terraform/modules/security/`](terraform/modules/security/): `kms.tf`, `secrets.tf`, `main.tf`.

### Roles (Learner Lab limitation)
The lab forbids creating IAM roles and policies. The Terraform code therefore has **no** `aws_iam_role` /
`aws_iam_policy` resources: every instance uses the existing `LabInstanceProfile` (role `LabRole`), passed
by name. The LabRole ARN is built from `sts:GetCallerIdentity`, so `plan` does not depend on IAM read access.
LabRole is broader than needed (the gap). The policies we would attach in a real account, one role per VM role,
are in [`docs/iam/`](docs/iam/README.md):

- **k3s node**: read only `app/secret_key`, `db/app_rw`, `k3s/token`; read/write only `items/*` in the bucket;
  pull only the `ci-aibol-amantai-2384-app` ECR repo; logs/metrics in its own namespace; `kms:Decrypt` only via
  Secrets Manager / S3 ([k3s-node-policy.json](docs/iam/k3s-node-policy.json)).
- **DB node**: read only `db/*` secrets; read/write only `backups/*`; no ECR, no app secrets
  ([db-node-policy.json](docs/iam/db-node-policy.json)).

### Secrets
All generated by `random_password`, stored in **Secrets Manager** (available in this lab), encrypted with the
CMK `alias/ci-aibol-amantai-2384`:

| Secret name | Content | Generated as | Read by |
|---|---|---|---|
| `ci-aibol-amantai-2384/db/admin` | PostgreSQL schema owner | 24 chars, upper+lower+digit, no symbol | DB nodes (bootstrap) |
| `ci-aibol-amantai-2384/db/app_rw` | app DB user | same | DB nodes, deploy job → k8s Secret |
| `ci-aibol-amantai-2384/db/app_ro` | read-only user | same | DB nodes |
| `ci-aibol-amantai-2384/db/replicator` | replication user | same | DB primary + replica |
| `ci-aibol-amantai-2384/app/secret_key` | app SECRET_KEY | 48 chars (app requires ≥ 32) | deploy job → k8s Secret |
| `ci-aibol-amantai-2384/k3s/token` | k3s join token | 64 chars | k3s server + agents at boot |

The variant policy is min length **13** with **no symbol required**. The generated passwords are 24 characters with
no symbols, and a validation enforces `db_password_length >= password_min_length`.
Instances read secrets at boot with the instance profile and write them to `*_FILE` paths with mode `0400`
(steps 3-4).

### Where secrets are NOT
- Not in git: `terraform.tfvars` has no secrets, and gitleaks runs in CI (TODO).
- Not in Terraform outputs: only names and ARNs are output, never `random_password.*.result`.
- Not in user data: boot scripts receive only the secret **name**.
- **Terraform state does contain them.** State is local, `.gitignore`d, and stays on the student's laptop.
  In a real account: an S3 backend with SSE-KMS, versioning, DynamoDB/S3 locking and access restricted to the CI role.
- `recovery_window_in_days = 0`: secrets are deleted at once on destroy, so the next session's apply does not
  fail on "scheduled for deletion". In production we would keep the 7-30 day window.

### Rotation plan for app_rw (no downtime)
Automatic rotation needs a Lambda with its own IAM role, which the lab cannot create. Manual plan:
1. Create a second login role `app_rw_b` with the same grants (or use the two-user scheme the AWS rotation
   template uses).
2. Write the new password to the secret as a new version, `AWSPENDING`, then promote it to `AWSCURRENT`.
3. Re-run the deploy job: it recreates the k8s Secret, and a rolling restart makes pods reconnect with the new
   credentials while old pods still work.
4. Once all pods are on the new user, disable the old login. TODO: perform it once (stretch).

## 9. Containers and CI/CD
TODO

## 10. Security checks: findings table
TODO

## 11. Infrastructure as Code
Modules: `network`, `security`, `storage` (done); `database`, `compute`, `monitoring` (skeletons).
State: local backend, `terraform.tfstate` is .gitignored (it contains generated passwords) and stays on the
student's laptop. Learner Lab wipes resources when the lab is reset, so an S3 backend would be lost together
with them. TODO: fmt/validate in CI.

Timings so far: network module, 52 resources. `destroy` took **91 s** (evidence/net-99-destroy.txt). The first network `apply` was
interrupted while it waited for the NAT Gateway. The orphaned NAT was brought back under Terraform with
`terraform import`, and the apply then finished in 18 s. A clean, uninterrupted full-platform
apply will be timed at the end (TODO).

## 12. Monitoring and logging
TODO

## 13. High availability, Well-Architected and cost
TODO. Running cost log: [COST_LOG.md](COST_LOG.md).

## 14. Reflection
TODO

### Sources and tools
- k3s networking requirements (inbound ports): https://docs.k3s.io/installation/requirements#networking
- AWS VPC docs: NACL rules and ephemeral ports; traffic that NACLs and SGs do not filter (Amazon DNS, IMDS, Time Sync).
- AWS docs: Secrets Manager `recovery_window_in_days`, S3 lifecycle minimums (STANDARD_IA ≥ 30 days), `kms:ViaService`.
- AI assistant: Claude Code (Anthropic) was used to draft the Terraform modules, the ADR and this report skeleton.
  The student reviewed every file and can explain it.
