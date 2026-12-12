# CSS4005 Final Project Report: ci-aibol-amantai-2384

> Built from REPORT_TEMPLATE. Every claim links to a file in this repo or to an
> evidence item in `evidence/` (see EVIDENCE_TODO.md). Sections marked TODO are filled
> in as each module is finished.
>
> **Working status (remove before submission).** Done and evidenced live: steps 1-3 (network, security + storage,
> database; live session 2026-12-09, then destroyed). Markers `TODO(шаг N)` refer to the remaining build steps:
> шаг 4 = ECR image + k3s cluster + workload; шаг 5 = ALB/HTTPS, autoscaling, load test; шаг 6 = CI/CD + monitoring;
> шаг 7 = drills (DB failover, node/zone failure, self-healing); шаг 8 = cost, Well-Architected, final clean
> apply/destroy timing; шаг 9 = final report polish. `TODO(student)` = only the student can provide it.
> The section-by-section status table is at the end of this file.

## 0. Cover

| | |
|---|---|
| Student | Aibol Amantai, student ID: S23067378 |
| Course / stream | CSS4005: TODO(student): ENG-1 or ENG-2 |
| Track | AWS: AWS Academy Learner Lab |
| Region / zones | `us-east-1`, zones `us-east-1a`, `us-east-1b` |
| Repository | https://github.com/Aibolll/css4005-final (TODO(student): make sure it is public before submission) |
| Demo video (if torn down) | TODO(шаг 9) |
| Submission date | TODO(student) |

## 1. Variant applied

All values live in one file: [`terraform/terraform.tfvars`](terraform/terraform.tfvars). It contains no secrets.

| Field | My value | Where it is applied (file / screenshot) |
|---|---|---|
| theme | Student startups (items = startups) | `app_name`, `item_type` in tfvars → `APP_NAME` ConfigMap: TODO(шаг 4) |
| resource_prefix | `ci-aibol-amantai-2384` | `Name` of every resource (`${var.name_prefix}-…`), `Project` tag via provider `default_tags` ([providers.tf](terraform/providers.tf)); evidence net-03…net-08 |
| vpc_cidr | `10.204.0.0/16` | [modules/network/main.tf](terraform/modules/network/main.tf), 6 × /24 subnets (§3) |
| traffic_pattern | steady | HPA 50 % with a 5-min scale-down window ([50-hpa.yaml](k8s/50-hpa.yaml)); ASG target tracking 60 % CPU, warm-up 300 s ([alb.tf](terraform/modules/compute/alb.tf)); k6 steady plateau ([loadtest/](loadtest/README.md)). Live results TODO(шаг 5) |
| rpo | 15 min | streaming replica + `pg-backup.timer` and `ebs-snapshot.timer` every 15 min (`backup_interval_minutes = var.rpo_minutes`, [main.tf](terraform/main.tf)); [ADR-003](docs/adr/0003-backups-rpo-15-min.md) |
| rto | 30 min | [restore-test.sh](terraform/modules/database/scripts/restore-test.sh) PASS/FAIL against 30 min; [failover.sh](terraform/modules/database/scripts/failover.sh) timing. Measured: restore **3 s** (near-empty DB, see §7) in [db-08-restore-test.txt](evidence/db-08-restore-test.txt); failover TODO(шаг 7) |
| monthly_budget_usd | 15 | [COST_LOG.md](COST_LOG.md): ~$0.12 spent after 3 sessions (own estimate); lab spend counter screenshot TODO(student): add to `evidence/`; budget alert attempt TODO(шаг 8) |
| db_engine | postgresql | PostgreSQL 17 on EC2: primary 10.204.20.10 (1a) + replica 10.204.21.10 (1b) ([database/main.tf](terraform/modules/database/main.tf)) |
| clickhouse_required | no | not deployed (`clickhouse_required = false`) |
| cluster | k3s-on-autoscaled-vms | TODO(шаг 4): k3s server + agent ASG (min 2, max 4) |
| hpa_cpu_target | 50 | TODO(шаг 4): HPA manifest |
| password_min_length | 13 | DB: `credcheck.password_min_length = 13` ([bootstrap-db.sh](terraform/modules/database/scripts/bootstrap-db.sh)); app: `PASSWORD_MIN_LENGTH` default 13 ([security.py](app/security.py)); CI: [test_password_policy.py](tests/test_password_policy.py). Live DB evidence: [db-05-demo.txt](evidence/db-05-demo.txt) |
| password_require_symbol | no | DB: `credcheck.password_min_special = 0`; app: `PASSWORD_REQUIRE_SYMBOL=false`; CI test; generated passwords have no symbols |
| alert_cpu_pct | 70 | TODO(шаг 6): CloudWatch alarm |
| alert_5xx_per_min | 10 | TODO(шаг 6): CloudWatch alarm |
| backup_retention_days | 14 | S3 lifecycle: `backups/` expire after 14 d, noncurrent versions after 14 d ([storage/main.tf](terraform/modules/storage/main.tf)); `ebs-snapshot.sh` deletes snapshots older than 14 d ([ebs-snapshot.sh](terraform/modules/database/scripts/ebs-snapshot.sh)). Evidence: lifecycle [st-02-lifecycle.json](evidence/st-02-lifecycle.json), snapshot tag `RetentionDays=14` [db-07-snapshots.json](evidence/db-07-snapshots.json) |

## 2. Architecture

### 2.1 Diagram
![Architecture](docs/architecture.drawio.png)

Source: [docs/architecture.drawio](docs/architecture.drawio). The diagram was drawn as the target design before the
build. TODO(шаг 9):
- fix the overlapping labels and add the `us-east-1b` zone label;
- replace the "WAL / dumps" arrow with "pg_dump every 15 min": there is **no** WAL archiving, see ADR-003;
- re-check it against the final k3s/ALB/monitoring build.

### 2.2 Shared responsibility
| Layer | AWS (provider) | Us (this design) |
|---|---|---|
| Physical, hypervisor, AZ power/network | yes | no |
| EC2, EBS, S3, KMS, Secrets Manager services themselves | yes | no |
| VPC design, subnets, routes, SGs, NACL | gives the tools | **us**: §3 |
| Guest OS (Ubuntu) patching, hardening | no | **us**: unattended-upgrades, IMDSv2, no SSH (§4) |
| **Database** (install, config, replication, backups, failover, upgrades, monitoring) | nothing: we chose not to use RDS | **us**: all of §7. With RDS, AWS would do backups, patching and failover |
| Encryption at rest / in transit configuration | KMS hardware, TLS endpoints | **us**: CMK, SSE-KMS, `sslmode=require`, TLS-only bucket policy |
| Identity | IAM service; in the lab, `LabRole` is fixed by the lab owner | **us**: least-privilege design ([docs/iam/](docs/iam/README.md)), not enforceable in the lab |
| Kubernetes control plane and nodes (k3s on EC2) | nothing (not EKS) | **us**: TODO(шаг 4) |
| Application code, secrets handling, data | no | **us** |

Self-hosting PostgreSQL moves the whole DB row from AWS to us. That is why §7 needs our own backup scripts,
a restore test and a failover drill.

### 2.3 Architecture Decision Records (≥ 4)

| # | Decision | File |
|---|---|---|
| ADR-001 | One NAT Gateway for both AZs + free S3 gateway endpoint | [docs/adr/0001-single-nat-gateway.md](docs/adr/0001-single-nat-gateway.md) |
| ADR-002 | PostgreSQL 17 on Ubuntu 24.04, async streaming replication, credcheck, manual failover | [docs/adr/0002-postgresql-async-replication.md](docs/adr/0002-postgresql-async-replication.md) |
| ADR-003 | Backups for RPO 15 min: replica + pg_dump to S3 + script EBS snapshots (DLM is hourly and needs a role) | [docs/adr/0003-backups-rpo-15-min.md](docs/adr/0003-backups-rpo-15-min.md) |
| ADR-004 | Learner Lab: the S3 bucket is created by a script (`terraform_data`) because an SCP denies `s3:GetBucketObjectLockConfiguration`; all bucket settings stay Terraform resources | [docs/adr/0004-lab-s3-bucket-workaround.md](docs/adr/0004-lab-s3-bucket-workaround.md) |
| ADR-005 | k3s: one server (fixed IP, tainted) + agent ASG min 2/max 4; ingress ALB → Traefik NodePort; deploy via SSM with automatic rollback | [docs/adr/0005-k3s-on-asg.md](docs/adr/0005-k3s-on-asg.md) |
| ADR-006 | HTTPS: self-signed certificate (Terraform `tls`) imported into ACM, TLS 1.2/1.3 policy, 80 → 443 redirect | [docs/adr/0006-self-signed-tls-acm.md](docs/adr/0006-self-signed-tls-acm.md) |
| ADR-007 | CI/CD: gates (gitleaks, Trivy HIGH+CRITICAL with `.trivyignore`, IaC), push with lab credentials as GitHub secrets behind `DEPLOY_ENABLED`, deploy via SSM Run Command, smoke test + rollback | [docs/adr/0007-cicd-lab-credentials-ssm-deploy.md](docs/adr/0007-cicd-lab-credentials-ssm-deploy.md) |
| ADR-008 | Observability: CloudWatch alarms/dashboard, custom metrics from systemd timers, fluent-bit → CloudWatch Logs, optional $15 budget | [docs/adr/0008-observability-cloudwatch-fluent-bit.md](docs/adr/0008-observability-cloudwatch-fluent-bit.md) |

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
gateway endpoint route (S3 traffic bypasses the NAT).

Evidence (session 1, 2026-12-09):
- [net-03-vpc.txt](evidence/net-03-vpc.txt): the VPC and its CIDR;
- [net-04-subnets.txt](evidence/net-04-subnets.txt): 6 subnets, AZ, CIDR, `MapPublicIpOnLaunch = False`;
- [net-05-routes.txt](evidence/net-05-routes.txt): routes to IGW / NAT plus the S3 endpoint (`vpce-…`) routes;
- [net-10-nat.txt](evidence/net-10-nat.txt): one NAT in public-a;
- [net-02-outputs.txt](evidence/net-02-outputs.txt): Terraform subnet plan output.

- [net-09-resource-map.png](evidence/net-09-resource-map.png): console VPC Resource map: 6 subnets in 2 AZs, 4 route tables, IGW, NAT, S3 endpoint.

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
Evidence:
- [net-06-sg-rules.txt](evidence/net-06-sg-rules.txt): all rules, sources are SG references;
- [net-07-no-public-inbound.txt](evidence/net-07-no-public-inbound.txt): the only `0.0.0.0/0` inbound rules are sg-alb 80/443;
- [net-06b-sg-list-console.png](evidence/net-06b-sg-list-console.png): console list of the project SGs;
- [net-06c-sg-db-inbound.png](evidence/net-06c-sg-db-inbound.png): sg-db inbound = exactly 2 rules, 5432 from sg-app and from sg-db (SG references, no CIDR).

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

Evidence: [net-08-nacl.txt](evidence/net-08-nacl.txt).

### DB unreachable test (done, session 3, 2026-12-09)
We used two temporary `t3.micro` probe instances (module [netprobe](terraform/modules/netprobe/main.tf), enabled only
with `-var enable_network_probes=true`, destroyed with the rest) instead of Reachability Analyzer ($0.10 per analysis).

| From | To | Result | Evidence |
|---|---|---|---|
| Internet (student laptop) | NAT EIP :5432 and 10.204.20.10:5432 | `TcpTestSucceeded = False`; the DB nodes have **no public IP** | [net-11-db-no-public-ip.txt](evidence/net-11-db-no-public-ip.txt) |
| public tier (probe in public-a, own SG) | 10.204.20.10 / 10.204.21.10 :5432 | **BLOCKED** (no TCP handshake, 6 s timeout) | [net-12-from-public-probe.txt](evidence/net-12-from-public-probe.txt) |
| app tier (probe in app-a with sg-app) | 10.204.20.10 / 10.204.21.10 :5432 | **CONNECTED** (the allowed path) | [net-13-from-app-probe.txt](evidence/net-13-from-app-probe.txt) |

So the only path to 5432 is from sg-app. The public probe is stopped by sg-db (source is not sg-app) and, as a
second layer, by NACL rule 190 (public subnet CIDR is not in rules 100/101/110/111).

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
- Console: [db-01-instances-console.png](evidence/db-01-instances-console.png): DB nodes t3.small in us-east-1a / 1b with
  no public IP (the t3.micro with a public IP is the temporary `probe-public`).
- Evidence: [db-03-status-primary.txt](evidence/db-03-status-primary.txt) and
  [db-04-status-replica.txt](evidence/db-04-status-replica.txt), output of
  [db-status.sh](terraform/modules/database/scripts/db-status.sh):
  - `systemctl status postgresql@17-main` active;
  - the timers;
  - `ss -tulpn`: PostgreSQL on `127.0.0.1` and the private IP only;
  - secret files `-r-------- postgres`.
- **Finding (open)**: the same `ss -tulpn` output shows **port 22 listening** (`ssh.socket`, enabled by default in
  Ubuntu 24.04). It is not reachable: no SG or NACL rule allows 22, and there is no key pair. Still, an unused
  listener should be off. TODO(шаг 4): `systemctl disable --now ssh.socket ssh.service` in bootstrap, then re-capture.
- TODO(student): evidence that `unattended-upgrades` is active (today the claim above is based on the code only).

### Kubernetes cluster (code written in step 4, NOT yet run live)
Code: [`terraform/modules/compute/`](terraform/modules/compute/) (`k3s.tf`, `ecr.tf`, `scripts.tf`,
[`templates/k3s-node.sh.tftpl`](terraform/modules/compute/templates/k3s-node.sh.tftpl),
[`scripts/`](terraform/modules/compute/scripts/)), manifests in [`k8s/`](k8s/). Decision: [ADR-005](docs/adr/0005-k3s-on-asg.md).

**Build:**
- k3s **server**: `aws_instance`, t3.small, app-a, fixed IP 10.204.10.10, taint `CriticalAddonsOnly=true:NoSchedule`.
- **Agents**: launch template + ASG `min 2 / desired 2 / max 4` over app-a and app-b. Instance cap checked by a
  Terraform `check` block: 1 + 4 + 2 DB (+2 probes) ≤ 9.
- Each node:
  - reads the join token from Secrets Manager into a 0400 file; user data holds only the secret *name*;
  - labels itself `topology.kubernetes.io/zone=<AZ>`;
  - disables and masks `ssh.socket`;
  - uses IMDSv2 with hop limit 2;
  - has an encrypted root disk.
- Agents install exactly the server's k3s version, which the server publishes to S3.
- Nodes are created only after NAT + private routes exist (`module.network.egress_ready`). Boot scripts retry
  apt/curl/S3 and stop with a clear `FATAL` message.

**Workload** ([k8s/](k8s/)):
- `Deployment` ([20-deployment.yaml](k8s/20-deployment.yaml)):
  - 2 replicas, RollingUpdate `maxSurge 1 / maxUnavailable 0`, `revisionHistoryLimit 10`;
  - requests 100m/160Mi, limits 500m/384Mi;
  - startup + liveness `/healthz`, readiness `/readyz`;
  - `runAsNonRoot` (uid 10001), read-only root FS, all capabilities dropped, seccomp RuntimeDefault, no SA token;
  - `topologySpreadConstraints` on `topology.kubernetes.io/zone` (DoNotSchedule) and hostname;
  - no toleration, so pods never run on the server.
- `Service` ClusterIP → `Ingress` (Traefik) ([40-ingress.yaml](k8s/40-ingress.yaml)).
- `ConfigMap` ([10-configmap.yaml](k8s/10-configmap.yaml)): values come from Terraform through the server's
  env file. `DB_URL` keeps the `${DB_PASSWORD}` placeholder and uses `sslmode=require`.
- `HPA` autoscaling/v2: CPU 50 % (variant), min 2, max 6, scale-down window 5 min ([50-hpa.yaml](k8s/50-hpa.yaml)).
- `PDB` `minAvailable: 1`.
- Namespace with Pod Security `restricted` enforced.

**Secret at deploy time**: [deploy.sh](terraform/modules/compute/scripts/deploy.sh), run on the server through
SSM:
- reads `app/secret_key` and `db/app_rw` from Secrets Manager into a 0700 temp dir and creates Secret
  `campus-app-secrets`;
- the Secret is mounted as files (`SECRET_KEY_FILE`, `DB_PASSWORD_FILE`, mode 0440);
- a hash of the values goes into a pod annotation, so a rotated secret triggers a rolling restart.

**Rolling update / rollback**:
- `deploy.sh` waits for `kubectl rollout status`. If the rollout fails, it runs `rollout undo` automatically and
  exits 1.
- Manual rollback: [rollback.sh](terraform/modules/compute/scripts/rollback.sh) `[revision]`.

Validation done without a cloud:
- `terraform validate`;
- the manifests rendered with sample values ([scripts/render-k8s.sh](scripts/render-k8s.sh)) and parsed as YAML,
  with structure checks.

`kubectl --dry-run=client` cannot run without a cluster. Schema validation (kubeconform) runs in CI (step 6).

TODO(шаг 4, live):
- `kubectl get nodes -L topology.kubernetes.io/zone`;
- `kubectl get pods -A -o wide` (nothing Pending);
- pods spread over both zones;
- HPA, rollout history, a rollback.

Node/zone failure drill: TODO(шаг 7).

## 5. Load balancing and auto scaling
Code written in step 5, **not yet run live**: [`terraform/modules/compute/alb.tf`](terraform/modules/compute/alb.tf).

| Piece | Setting |
|---|---|
| ALB | internet-facing, public-a + public-b (2 zones), sg-alb, `drop_invalid_header_fields`, no deletion protection (lab) |
| Listener :80 | `301` → HTTPS |
| Listener :443 | `ELBSecurityPolicy-TLS13-1-2-2021-06`, self-signed certificate imported into ACM ([ADR-006](docs/adr/0006-self-signed-tls-acm.md)) |
| Target group | HTTP to NodePort 30080 (Traefik) on the agents, registered by `aws_autoscaling_attachment`; health check `GET /readyz` → 200, every 15 s, 2 healthy / 3 unhealthy; deregistration delay 30 s |
| Pod scaling | HPA CPU **50 %** of requests, 2-6 pods, scale-up window 60 s, scale-down 300 s |
| Node scaling | ASG target tracking, `ASGAverageCPUUtilization` = **60 %**, warm-up 300 s, min 2 / max 4 |

**Why this fits `steady`:**
- One reactive target-tracking policy per layer. Steady traffic does not need scheduled or predictive scaling.
- Long stabilization windows avoid flapping. Node target 60 % > pod target 50 % and < CPU alarm 70 %: pods
  scale first, then nodes, before the alarm fires.

**Load test**: k6 ([loadtest/steady.js](loadtest/steady.js)):
- 2 min ramp → 10 min flat plateau (40 VUs) → 2 min ramp-down;
- mix of `GET /api/items`, `POST /api/admin/check-password` and `GET /info`;
- thresholds: errors < 1 %, p95 < `P95_MS` (default 1200 ms, because the laptop in Kazakhstan → us-east-1 adds network latency; the server-side p95 is the ALB `TargetResponseTime` on the dashboard).

How the graphs are captured: [loadtest/README.md](loadtest/README.md).

TODO(шаг 5, live):
- target health = healthy;
- `curl -k` 80 → 301 and 443 → 200;
- certificate details;
- k6 summary, HPA/pod/node graphs.

Self-healing demo (pod kill + node terminate): TODO(шаг 7).

Self-healing demo: TODO(шаг 7).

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

Evidence (session 3, read back from the AWS API after apply):
- [st-01-bucket-settings.txt](evidence/st-01-bucket-settings.txt): versioning `Enabled`, all 4 Block Public Access
  flags `true`, SSE `aws:kms` with our key + `BucketKeyEnabled`, `BucketOwnerEnforced`, the `DenyInsecureTransport`
  policy and the `Project` tag;
- [st-02-lifecycle.json](evidence/st-02-lifecycle.json): the 3 lifecycle rules (`expire-noncurrent-versions`,
  `attachments-to-standard-ia`, `backups-retention`).

Not yet:
- Console screenshots:
  - [st-06-bucket.png](evidence/st-06-bucket.png): bucket objects (`backups/`, `scripts/`);
  - [st-07-permissions-console.png](evidence/st-07-permissions-console.png): Block all public access On + TLS-only policy;
  - [st-08-properties-console.png](evidence/st-08-properties-console.png): versioning Enabled, tags;
  - [st-09-lifecycle-console.png](evidence/st-09-lifecycle-console.png): 3 lifecycle rules Enabled.
- TODO(student): anonymous-access and plain-HTTP denial tests and the object-versions listing (`st-03`…`st-05`).
- Presigned URLs (code done in step 4, [app/storage.py](app/storage.py)):
  - with `STORAGE_BACKEND=s3`, `GET /api/items/{id}/attachment` answers **307** to a SigV4 presigned S3 URL,
    valid **300 s** (`PRESIGN_EXPIRES_SECONDS`, capped at 3600);
  - `GET …/attachment/url` returns the link as JSON;
  - the bucket stays private;
  - unit tests check the signature, expiry, cap and header-safe file names ([tests/test_presign.py](tests/test_presign.py)).
- TODO(шаг 4, live): the link works (200) and returns 403 *Request has expired* after 5 min.

### DB data disk and snapshots
- Separate 10 GB gp3 data volume per DB node, `Encrypted = True` (CMK), next to a separate 10 GB root volume:
  [db-02-volumes.txt](evidence/db-02-volumes.txt), console [db-02b-volumes-console.png](evidence/db-02b-volumes-console.png); mounted at `/var/lib/postgresql` (`lsblk`/`df` in
  [db-03-status-primary.txt](evidence/db-03-status-primary.txt)).
- Snapshot every 15 min by a systemd timer. Run log: [db-06-backup-snapshot-run.txt](evidence/db-06-backup-snapshot-run.txt).
  Snapshots with tags `Project`, `CreatedBy=ebs-snapshot.sh`, `RetentionDays=14`:
  [db-07-snapshots.json](evidence/db-07-snapshots.json). The 14-day deletion is done by the script; it was not
  observed live (a lab session lasts hours, not 14 days).
- Console: [db-10-snapshots-console.png](evidence/db-10-snapshots-console.png): 2 snapshots (21:45, 21:48), Completed,
  Encrypted with the `ci-aibol-amantai-2384` key (a third was created later, see `db-07`);
  [db-11-s3-backups.png](evidence/db-11-s3-backups.png): the two pg_dump files in `backups/campus/`.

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

Evidence (session 3, 2026-12-09):
- primary: `pg_stat_replication`: `replica | 10.204.21.10 | streaming | async`, write/replay lag about 1-4 ms,
  slot `replica_slot` active ([db-03-status-primary.txt](evidence/db-03-status-primary.txt));
- replica: `in_recovery = t`, `pg_stat_wal_receiver` status `streaming` from 10.204.20.10
  ([db-04-status-replica.txt](evidence/db-04-status-replica.txt));
- a row inserted on the primary by db-demo.sh is readable on the replica
  ([db-09-replication-proof.txt](evidence/db-09-replication-proof.txt)).

These lags were measured on an idle database, so they say nothing about lag under load. Replication-lag
monitoring: TODO(шаг 6).

Bootstrap did not work the first time. Fixes found live:
- `createcluster.conf` was overwritten, so `conf.d` was missing;
- credcheck's history table was exposed in the app DB;
- the launch-template SG conflicted with the fixed private IP.

All three were fixed in the scripts and Terraform (see the commit `Steps 1-3`); the run logs are `evidence/s2-*.txt`.

### Roles ([roles.sql](terraform/modules/database/scripts/roles.sql))
| Role | Rights | Denied action shown ([db-demo.sh](terraform/modules/database/scripts/db-demo.sh)) |
|---|---|---|
| `admin` | owns database `campus`, schema `public` and table `items`; not used by the app | (owner) |
| `app_rw` | `SELECT, INSERT, UPDATE, DELETE` on `items`, `USAGE, SELECT` on `items_id_seq` (+ default privileges for future admin tables); **no DDL**; connection limit 50 | `CREATE TABLE hack` → *permission denied for schema public*; `DROP TABLE items` → *must be owner of table items* |
| `app_ro` | `SELECT` on `items` only (+ default privileges); `default_transaction_read_only = on`; connection limit 10 | `INSERT` → *cannot execute INSERT in a read-only transaction*; in a `READ WRITE` transaction → *permission denied for table items* |
| `replicator` | `REPLICATION` only | n/a |

The template app runs `create_all()` at startup and would need `CREATE` on the schema. Here `admin` creates the
`items` table at bootstrap, and `create_all()` skips existing tables. So `app_rw` is DML-only, stricter than the
template's example script.

Evidence: [db-05-demo.txt](evidence/db-05-demo.txt): the allowed actions succeed, and every denied action above
fails with exactly the quoted error.

### Password policy (min 13, symbol not required)
- **DB**: the `credcheck` extension (`shared_preload_libraries`). Settings: `password_min_length = 13`,
  `password_min_special = 0`, upper/lower/digit ≥ 1, `encrypted_password_allowed = off`. The built-in
  `passwordcheck` cannot be used: its minimum length is hard-coded to 8. The extension objects (including the
  password-history table) live in the maintenance DB `postgres`, not in `campus`, so app roles cannot read them.
- **App**: `/api/admin/check-password` uses `PASSWORD_MIN_LENGTH=13` and `PASSWORD_REQUIRE_SYMBOL=false`
  ([security.py](app/security.py)). A symbol is reported but not required.
- **CI**: the step *Password policy* runs [test_password_policy.py](tests/test_password_policy.py). It reads the
  variant from `terraform.tfvars`, checks the app defaults and the boundary cases (12 chars rejected, 13 accepted,
  no symbol accepted), and checks that the Terraform generator settings always produce compliant passwords.
- Evidence: [db-05-demo.txt](evidence/db-05-demo.txt):
  - `credcheck.password_min_length = 13`, `password_min_special = 0`;
  - 9 characters → *password length should match … (13)*; 12 characters → same error;
  - no upper-case letter → *does not contain … password_min_upper*;
  - 19 characters with upper/lower/digit and **no symbol** → `CREATE ROLE` succeeds.
- App endpoint evidence on the live cluster: TODO(шаг 4) (`db-13-check-password-api.txt`). CI step screenshot:
  TODO(student).

### Backups and RPO 15 min
| Layer | Schedule | Where | Retention |
|---|---|---|---|
| Streaming replica (other AZ) | continuous | replica node | n/a |
| `pg_dump -Fc` ([pg-backup.sh](terraform/modules/database/scripts/pg-backup.sh)) | systemd timer `*:0/15` | `s3://ci-aibol-amantai-2384-files/backups/campus/` (SSE-KMS, via S3 endpoint) | S3 lifecycle 14 d |
| EBS snapshot of the data disk ([ebs-snapshot.sh](terraform/modules/database/scripts/ebs-snapshot.sh)) | systemd timer `*:0/15`, `CHECKPOINT` first | EBS snapshots tagged `Project`, `CreatedBy` | script deletes snapshots > 14 d |

Both timers run only on the current primary (`pg_is_in_recovery()`). Evidence:
- [db-06-backup-snapshot-run.txt](evidence/db-06-backup-snapshot-run.txt): `systemctl list-timers` with the next
  run 15 min later, `pg-backup: OK s3://…/campus-20261209T164838Z.dump`, `ebs-snapshot: created snap-…`;
- the timers had already fired by themselves at 16:45 UTC, right after bootstrap (two dumps in S3 by then). DLM is not used: its minimum is 1 hour and
it needs an IAM role, which the lab forbids. Worst-case data loss: ≤ 15 min (both nodes lost). On failover:
replication lag.

### Restore test ([restore-test.sh](terraform/modules/database/scripts/restore-test.sh))
Newest dump from S3 → fresh database `campus_restore_test` → row count and newest row compared with the live DB
→ total time against RTO 30 min → PASS/FAIL. Log in `/var/log/campus-db/`.

**Measured (2026-12-09)**: download 2 s + restore 1 s = **3 s total**, RTO 1800 s → **PASS**. Data check: 1 row
in both, newest restored row = `Demo startup` ([db-08-restore-test.txt](evidence/db-08-restore-test.txt)).

**Caveat**: the database held one row (5 KB dump), so 3 s says the procedure works, not how long a real
restore takes. Restore time grows with data size. A meaningful number needs a seeded DB, TODO(шаг 7): load
e.g. 100k rows, re-run. Also, this test restores the *logical* dump. Restoring the EBS snapshot (new volume →
attach → start PostgreSQL) was not timed.

### Failover drill ([failover.sh](terraform/modules/database/scripts/failover.sh))
1. Stop the primary instance (`aws ec2 stop-instances`), note t0.
2. On the replica: `failover.sh`. It refuses while the old primary still answers (split brain). It shows the
   replay lag (data loss), runs `pg_promote()` and times it, and re-tags the node `DbRole=primary`.
3. Point the app's `DB_HOST` to 10.204.21.10 (ConfigMap + rollout, k8s step) and note t1 when `/readyz` = 200.
4. RTO = t1 − t0 (target < 30 min); RPO = replay lag (seconds).
TODO(шаг 7): measured values. The drill was deliberately postponed to the session with the k3s cluster, so
that step 3 measures real app downtime. After the drill, the old primary is rebuilt as a replica (lab: destroy/apply;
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
Instances read secrets at boot with the instance profile and write them to `*_FILE` paths with mode `0400`.
On DB nodes this is verified in [db-03-status-primary.txt](evidence/db-03-status-primary.txt) (`-r-------- postgres`
for admin, app_ro, app_rw, replicator). k3s nodes and pods: TODO(шаг 4).
Console: [sec-01-secrets-list.png](evidence/sec-01-secrets-list.png): the 6 secrets (names and descriptions only, no
values); [sec-02-kms.png](evidence/sec-02-kms.png): the customer-managed key `ci-aibol-amantai-2384`, Enabled. The KMS
screenshot does not show the rotation setting. TODO(student): key rotation status, `terraform output` check and
LabRole screenshot (`sec-02b`, `sec-03`, `sec-05`).

### Where secrets are NOT
- Not in git: `terraform.tfvars` has no secrets. Before each commit, the staged diff was checked by a pattern scan
  (AWS key IDs, session tokens, private keys, `password = "…"`, state/plan files). This is a local `grep`, **not**
  gitleaks; gitleaks in CI is TODO(шаг 6).
- Not in the evidence files: the user data in the committed plans (`H4sI…`, gzip+base64) was decoded and contains
  only secret **names**. The `24-char` strings in `db-04` are WAL file names. AWS account ID and ARNs do appear in
  the logs: an account ID is not a secret.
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
Current CI ([.github/workflows/ci.yml](.github/workflows/ci.yml)) = the template's lint + tests, plus a separate step
**Password policy (variant ci-aibol-amantai-2384 - min 13, symbol not required)**.

A real "failed run that a check blocked": the first push of steps 1-3 failed on `ruff check` (bandit rules
S603/S607, `subprocess.run(["aws", …])` in [lab_bucket.py](terraform/modules/storage/scripts/lab_bucket.py)):
https://github.com/Aibolll/css4005-final/actions/runs/48358026359. It was fixed by a per-line `# noqa` with a
written justification (argv list, no shell, fixed subcommands, values only from our Terraform config). The rules
stay enabled for the rest of the code. Screenshots:
- [ci-01-failed-ruff.png](evidence/ci-01-failed-ruff.png): the failing ruff step; the later steps were skipped;
- [ci-01b-failed-run-summary.png](evidence/ci-01b-failed-run-summary.png): run #2, Failure;
- [ci-02-green.png](evidence/ci-02-green.png): runs #3 and #4 green after the fix.
- [ci-12-actions-history.png](evidence/ci-12-actions-history.png): run history (#1-#13): one red run (#2, ruff, fixed in #3), then all green, incl. #13, the first run of the full step 6 pipeline (push/deploy skipped: `DEPLOY_ENABLED` not set).

### Full pipeline (code written in step 6; deploy part NOT yet run live)
Workflow: [.github/workflows/ci.yml](.github/workflows/ci.yml). Decision and trade-offs:
[ADR-007](docs/adr/0007-cicd-lab-credentials-ssm-deploy.md).

| Stage | Job | Gate |
|---|---|---|
| lint + test | `test` | ruff (incl. bandit `S`), pytest, separate variant password-policy test |
| IaC syntax | `terraform` | `fmt -check -recursive`, `init -backend=false`, `validate` (no credentials, no plan) |
| secrets | `gitleaks` | gitleaks v8.30.1 over the **full history**, fail on any leak |
| IaC security | `iac-scan` | **Trivy config HIGH+CRITICAL → fail** (accepted IDs only via [.trivyignore](.trivyignore)); Checkov report-only; kubeconform `-strict` on rendered manifests |
| build | `build` | `docker build` with `GIT_SHA` label/env |
| image security | `build` | **Trivy image HIGH+CRITICAL (fixable) → fail** |
| push | `build` | ECR, **tag = full git SHA** (immutable repo, existing tag skipped), ECR scan-on-push result in the job summary. Only `main` + `DEPLOY_ENABLED=true` |
| deploy | `deploy` | upload `k8s/` + node scripts to S3 → **SSM Run Command** `deploy.sh <sha>` on the k3s server → `kubectl rollout status`; failed rollout → automatic `rollout undo` |
| smoke | `deploy` | through the ALB: `/readyz` = 200 and `/info.git_sha` = new SHA; failure → `rollback.sh` via SSM, run red |
| rollback | `rollback` | `workflow_dispatch` `action=rollback [revision]` |

**How CI authenticates in the lab:** no OIDC (needs IAM). The student stores the temporary lab credentials as
GitHub secrets `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` and `AWS_SESSION_TOKEN` at the start of each session
and sets the repository variable `DEPLOY_ENABLED=true`; after `terraform destroy` the variable is cleared, and
the credentials expire with the session. Without the variable, all gates still run on every push and PR, and
push/deploy are skipped. Least-privilege deploy policy for a real account: TODO(шаг 9) in `docs/iam/`.

Verified without the cloud (2026-12-11):
- actionlint (incl. shellcheck) on the workflow: clean;
- the local Trivy config/image gates exit 0 ([sec-07](evidence/sec-07-trivy-config-local.txt),
  [sec-08](evidence/sec-08-trivy-image-local.txt));
- gitleaks: no leaks ([sec-06](evidence/sec-06-gitleaks-local.txt));
- kubeconform: 13 resources valid.

TODO(шаг 6, live):
- green run with push + deploy, SHA tag in ECR;
- a run that a gate blocked;
- a bad-tag deploy with automatic rollback;
- a manual rollback run.

## 10. Security checks: findings table
Partial: steps 1-3 only. Rows marked TODO get filled when the tool runs in CI.

**Gate policy (decided 2026-12-11):** Trivy config and Trivy image both run with `--severity HIGH,CRITICAL --exit-code 1`,
so any HIGH or CRITICAL fails the build. Accepted findings are listed by ID with a reason in [`.trivyignore`](.trivyignore);
a new HIGH that is not listed there fails CI. The image scan adds `--ignore-unfixed`: a CVE with no patched package
cannot be fixed by us, and blocking on it would block every deploy; it is reported, not gated.

| Check | Tool | Finding | Severity | Status (fixed / accepted + why) |
|---|---|---|---|---|
| Secret scan | gitleaks v8.30.1 | full git history (HEAD `ce1f4b6`, 10 commits; gitleaks reports 9 scanned): **no leaks found** ([sec-06-gitleaks-local.txt](evidence/sec-06-gitleaks-local.txt), run locally in Docker on 2026-12-11) | n/a | **pass**; gitleaks in CI on every push: TODO(шаг 6) |
| Image scan | Trivy 0.77.0 (local, 2026-12-11) | image built from the Dockerfile (Debian 13 slim + Python deps): **0 CRITICAL, 0 HIGH with a fix available**; 47 HIGH in Debian base packages (util-linux, ncurses, systemd libs, perl-base, sqlite…) have **no fixed version** yet; Python packages: 0 ([sec-08-trivy-image-local.txt](evidence/sec-08-trivy-image-local.txt)) | high (unfixed) | **pass** for the gate; the unfixed ones are **accepted**: no patched package exists, a rebuild picks the fix up as soon as Debian ships it (`--ignore-unfixed`); CI gate + ECR scan on push: TODO(шаг 6, live) |
| IaC: KSV-0109 (HIGH) | Trivy config | `k8s/10-configmap.yaml`: "ConfigMap stores secrets" on keys `PASSWORD_MIN_LENGTH` / `PASSWORD_REQUIRE_SYMBOL` | n/a (false positive) | **accepted** (`.trivyignore`): policy values 13 / false, not secrets; real secrets are a Secret from Secrets Manager; the app reads exactly these env names |
| IaC: AWS-0053 (HIGH) | Trivy config | `terraform/modules/compute/alb.tf`: "Load balancer is exposed publicly" | low | **accepted** (`.trivyignore`), design: the ALB is the only public entry (assignment: LB on 80/443); :80 → 301, the ALB reaches nodes only on NodePort 30080 |
| IaC: AWS-0131 (HIGH) | Trivy config | `terraform/modules/database/main.tf`: "Root block device is not encrypted" | n/a (false positive) | **accepted** (`.trivyignore`): the root disk comes from the launch template with `encrypted = true` + our KMS key; Trivy does not follow the template; live proof `evidence/db-02-volumes.txt`; not duplicated on the instance because that can force replacement of a running DB node |
| IaC scan | Trivy 0.77.0 config (local, 2026-12-11) / Checkov | Terraform + k8s + Dockerfile (incl. step 6 monitoring + `k8s/logging`): 0 CRITICAL, 3 HIGH (the three rows above), all accepted; with `.trivyignore` the gate exits 0 ([sec-07-trivy-config-local.txt](evidence/sec-07-trivy-config-local.txt)). **Known gap**: with no `aws_s3_bucket` resource (ADR-004), the S3 bucket checks do not evaluate the bucket; the settings are proven by the API evidence instead (§6) | n/a | **pass**; Checkov (report only) + CI run: TODO(шаг 6) |
| IaC: fluent-bit DaemonSet (below gate) | Trivy config | `k8s/logging/30-daemonset.yaml`: KSV-0012 / KSV-0023 / KSV-0125 (MEDIUM: runs as root, hostPath, registry not in Trivy's trusted list), KSV-0020 / 0021 / 0105 (LOW: uid/gid) | medium | **accepted** (below the HIGH gate, not in `.trivyignore`): reading root-owned container logs on the node needs root + hostPath `/var/log` (read-only); no capabilities, no privilege escalation, read-only image FS, own `privileged` namespace; image from the official fluent-bit registry, pinned tag |
| Code lint (security rules) | ruff (bandit S6xx) | S603/S607: subprocess call in `lab_bucket.py` | low | **accepted** with a per-line `noqa` + reason; CI run 48358026359 |
| Password policy | DB + app + CI test | DB rejects 9 and 12 characters and no upper-case; accepts 19 characters without a symbol ([db-05-demo.txt](evidence/db-05-demo.txt)); CI test step | n/a | **pass** (app endpoint live check TODO(шаг 4)) |
| Network review | manual | DB 5432 reachable only from sg-app (net-11/12/13); only 0/0 inbound = ALB 80/443 (net-07) | n/a | **pass** |
| Network review | manual | `ssh.socket` listens on :22 on DB nodes (db-03); not reachable (no SG/NACL rule, no key) | low | **fixed in code** (step 4: `disable --now` + `mask` in the DB and k3s bootstrap); live re-check TODO (db-12) |
| Storage review | manual | versioning, SSE-KMS, BPA ×4, ACLs off, TLS-only, lifecycle: all present (st-01/02) | n/a | **pass** |
| IAM review | manual | all instances use the broad `LabRole` | medium | **accepted**: lab limitation; least-privilege JSON in [docs/iam/](docs/iam/README.md) |
| TLS | manual | DB replication `sslmode=require`, app → DB `hostssl` + `sslmode=require`; ALB: TLS 1.2/1.3 policy, 80 → 301, **self-signed** certificate (not trusted by browsers) | low | **accepted**: no domain in the lab (ADR-006); live check TODO(шаг 5) |
| LB logging | manual / scanners | ALB access logs off (log delivery needs an SSE-S3 bucket; ours is SSE-KMS) | low | **accepted**: app + Traefik logs go to CloudWatch (step 6) |

## 11. Infrastructure as Code
Modules: `network`, `security`, `storage`, `database`, `netprobe` (done, applied live); `compute` (ECR, k3s,
ALB) and `monitoring` (code done in steps 4-6, `terraform validate` OK, not yet applied).
State: local backend, `terraform.tfstate` is .gitignored (it contains generated passwords) and stays on the
student's laptop. Learner Lab wipes resources when the lab is reset, so an S3 backend would be lost together
with them. `terraform fmt`/`validate` were run locally before every apply; in CI: TODO(шаг 6).
Provider: `hashicorp/aws ~> 6.0` (6.75.0 locked in `.terraform.lock.hcl`). **Other provider versions were not tested**
as a fix for the S3 SCP problem (ADR-004 explains why we did not pursue it).

Timings so far: network module, 52 resources. `destroy` took **91 s** (evidence/net-99-destroy.txt). The first network `apply` was
interrupted while it waited for the NAT Gateway. The orphaned NAT was brought back under Terraform with
`terraform import`, and the apply then finished in 18 s. A clean, uninterrupted full-platform
apply will be timed at the end, TODO(шаг 8).

Session 3 (2026-12-09): the full steps 1-3 stack is 104 resources, **destroy 103 s**
([s2-10-destroy.txt](evidence/s2-10-destroy.txt)), with an empty-account check afterwards
([s2-11-post-destroy-check.txt](evidence/s2-11-post-destroy-check.txt)). The apply is **not** a clean timing. It ran
in several parts (21:06-21:42) because live bugs were fixed in between (S3 SCP, EC2 SG parameter, bootstrap
scripts): see `evidence/s2-00`…`s2-09`. This is honest evidence of iterative fixing, not of reproducibility.

## 12. Monitoring and logging
Code written in step 6, **not yet run live**: [terraform/modules/monitoring/](terraform/modules/monitoring/),
[k8s/logging/](k8s/logging/), [k8s-metrics.sh](terraform/modules/compute/scripts/k8s-metrics.sh),
[db-metrics.sh](terraform/modules/database/scripts/db-metrics.sh). Decision:
[ADR-008](docs/adr/0008-observability-cloudwatch-fluent-bit.md).

**Dashboard** `ci-aibol-amantai-2384` (one page):

| Row | Widgets |
|---|---|
| 1. LB / app RED | Rate (requests/min), Errors (app 5xx, ALB 5xx, 4xx + alarm line), Duration (p50/p95/p99) |
| 2. Nodes | ALB healthy/unhealthy targets, node CPU (agents avg, server) with alarm 70 % and ASG target 60 %, ASG in-service/desired + k3s nodes Ready |
| 3. Pods / HPA | app pods ready, HPA current/desired, restarts; HPA CPU % vs target 50 % |
| 4. DB | replication lag + replicas streaming, data disk used %, DB node CPU |
| 5. Alarms | status of every alarm |

**Alarms** (all → SNS topic `ci-aibol-amantai-2384-alarms`, KMS-encrypted; e-mail subscription optional via
`TF_VAR_alert_email`):

| # | Alarm | Condition | Variant |
|---|---|---|---|
| 1 | `cpu-high-{k3s-agents,k3s-server,db-primary,db-replica}` | CPU > **70 %**, 2 × 5 min | alert_cpu_pct |
| 2 | `5xx-per-minute` | app 5xx + ALB 5xx > **10** in 1 min | alert_5xx_per_min |
| 3 | `unhealthy-targets` | UnHealthyHostCount > 0 for 2 min | |
| 4 | `p95-latency` | p95 TargetResponseTime > 1 s for 3 min | |
| 5 | `db-replication-lag` | lag > 60 s for 3 min, or **no data** (replica down) | RPO 15 min |
| 6 | `db-disk-{primary,replica}` | data disk > 80 % | |
| 7 | `app-pods-ready-low` | ready pods < 2 for 3 min, or no data | HPA min 2 |

**Logs:**
- fluent-bit DaemonSet (namespace `logging`, the only `privileged` one) ships every container log to:
  - `/ci-aibol-amantai-2384/app` for campus-app;
  - `/ci-aibol-amantai-2384/cluster` for Traefik access logs, CoreDNS and the rest.
- Retention 14 days, KMS-encrypted.
- The app's JSON line per request (`request_id`, `method`, `path`, `status`, `duration_ms`) becomes fields.
- Saved Logs Insights queries:
  - `follow-one-request-id`: the request id comes from the `x-request-id` response header;
  - `app-5xx-and-errors`;
  - `app-latency-by-path`.
- Known gap: PostgreSQL logs stay in journald on the DB VMs.

**Budget:** `aws_budgets_budget` $15 (80 % actual, 100 % forecast), behind `enable_budget` because the lab may
deny it. TODO(шаг 6, live): try once; if denied, document it here and in §13.

TODO(шаг 6, live):
- dashboard screenshot with traffic;
- alarm list;
- one alarm firing and resolving: 5xx or unhealthy targets, by scaling the app to 0 for 3 min;
- the request_id query result;
- log groups with streams per pod.

## 13. High availability, Well-Architected and cost
- Zone-failure drill: TODO(шаг 7).
- Well-Architected paragraphs, one per pillar: TODO(шаг 8), once the platform is complete.
- Cost:
  - our own running log, [COST_LOG.md](COST_LOG.md): ~$0.12 after 3 sessions, plus at worst $0.23 per KMS key
    pending deletion;
  - Pricing Calculator 24/7 estimate: TODO(шаг 8);
  - budget alert / lab counter screenshot: TODO(student).
- Teardown proof so far:
  - session 1: [net-99-teardown-check.txt](evidence/net-99-teardown-check.txt);
  - session 3: [s2-11-post-destroy-check.txt](evidence/s2-11-post-destroy-check.txt): 0 instances, volumes,
    snapshots, NAT, EIP, VPC, LB, secrets; bucket 404; KMS key `PendingDeletion`.

## 14. Reflection
*To be written by the student in their own words. Questions to answer (delete this line and the questions):*

- **The hardest problem and how you solved it.** Candidates from steps 1-3:
  - the orphaned NAT after an interrupted apply (`terraform import`);
  - the Learner Lab SCP that broke `aws_s3_bucket` (ADR-004);
  - bootstrap bugs found only on real VMs (`conf.d`, credcheck table permissions, launch template + fixed IP).

  Which one taught you the most, and why?
- **What would you do differently / next?** E.g.:
  - test boot scripts on a single throwaway VM before the full stack;
  - a seeded DB for a meaningful restore time;
  - disable `ssh.socket` from the start.
- **How did you use the AI assistant?** What did you ask it to do, and what did you check yourself? Where was it
  wrong or did it need correcting (e.g. bootstrap bugs it wrote and then fixed live)? How did you verify the code
  you can defend orally?

### Sources and tools
- k3s networking requirements (inbound ports): https://docs.k3s.io/installation/requirements#networking
- AWS VPC docs: NACL rules and ephemeral ports; traffic that NACLs and SGs do not filter (Amazon DNS, IMDS, Time Sync).
- AWS docs: Secrets Manager `recovery_window_in_days`, S3 lifecycle minimums (STANDARD_IA ≥ 30 days), `kms:ViaService`.
- AWS docs: troubleshooting S3 403 errors (explicit deny in an SCP): https://docs.aws.amazon.com/AmazonS3/latest/userguide/troubleshoot-403-errors.html
- KodeKloud forum: Terraform `aws_s3_bucket` read blocked by a lab SCP (similar case, `GetAccelerateConfiguration`):
  https://kodekloud.com/community/t/terraform-error-accessdenied-scp-on-s3-getaccelerateconfiguration-in-lab/492667
- credcheck extension: https://github.com/HexaCluster/credcheck; PostgreSQL apt repository (PGDG): https://wiki.postgresql.org/wiki/Apt
- AI assistant: Claude Code (Anthropic) was used to draft the Terraform modules, the ADR and this report skeleton.
  The student reviewed every file and can explain it.

---

## Report status (working table, remove before submission)

| Section | Status | Missing |
|---|---|---|
| 0 Cover | partial | stream, public-repo check, submission date, demo video |
| 1 Variant | partial | cluster, HPA, traffic, alarms (steps 4-6); lab counter screenshot |
| 2.1 Diagram | partial | fix labels, drop "WAL", match the final build |
| 2.2 Shared responsibility | done (design) | k3s row details after step 4 |
| 2.3 ADRs | 8 written | ADR-005…008 decisions need live confirmation |
| 3 Networking | **done** | none |
| 4 Compute / k8s | DB nodes done; cluster code done | live cluster evidence (step 4), ssh.socket re-check, unattended-upgrades proof, drills (step 7) |
| 5 LB / autoscaling | code done | live: target health, HTTPS check, load test graphs (step 5), self-healing (step 7) |
| 6 Storage | mostly done | presigned URL (step 4), st-03…05 tests |
| 7 Database | mostly done | failover drill (step 7), seeded restore timing, app endpoint check, replication lag monitoring |
| 8 Identity / secrets | partial | KMS rotation, outputs check, LabRole screenshot, k3s secret files, gitleaks |
| 9 CI/CD | code done | live: green deploy run, blocked run, auto-rollback, manual rollback |
| 10 Findings | mostly done (local scans) | CI-run links, Checkov summary, ECR scan result |
| 11 IaC | partial | fmt/validate in CI, clean apply timing |
| 12 Monitoring | code done | live: dashboard, alarm fire/resolve, request_id query, budget attempt |
| 13 HA / WA / cost | partial | drills, WA paragraphs, calculator estimate |
| 14 Reflection | questions only | written by the student |
