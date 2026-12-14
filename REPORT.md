# CSS4005 Final Project Report: ci-aibol-amantai-2384

> Built from REPORT_TEMPLATE. Every claim links to a file in this repo or to an
> evidence item in `evidence/` (see EVIDENCE_TODO.md). Sections marked TODO are filled
> in as each module is finished.
>
> **Working status (remove before submission).** Done and evidenced live: steps 1-3 (network, security + storage,
> database; session 3, 2026-12-09) and steps 4-6 (k3s + workload, ALB/HTTPS + load test, CI/CD + monitoring;
> session 4, 2026-12-12), plus the pod-delete and node-failure drills of step 7. Each session ended with
> `terraform destroy`. Markers `TODO(шаг N)` refer to what is left:
> шаг 7 = DB failover drill, zone failure, seeded restore; шаг 8 = cost, Well-Architected, final clean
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
| theme | Student startups (items = startups) | `app_name`, `item_type` in tfvars → `APP_NAME` ConfigMap ([10-configmap.yaml](k8s/10-configmap.yaml)); live: `/info` returns `"app":"Student Startups"` ([lb-04-https.txt](evidence/lb-04-https.txt)) |
| resource_prefix | `ci-aibol-amantai-2384` | `Name` of every resource (`${var.name_prefix}-…`), `Project` tag via provider `default_tags` ([providers.tf](terraform/providers.tf)); evidence net-03…net-08 |
| vpc_cidr | `10.204.0.0/16` | [modules/network/main.tf](terraform/modules/network/main.tf), 6 × /24 subnets (§3) |
| traffic_pattern | steady | HPA 50 % with a 5-min scale-down window ([50-hpa.yaml](k8s/50-hpa.yaml)); ASG target tracking 60 % CPU, warm-up 300 s ([alb.tf](terraform/modules/compute/alb.tf)); k6 ([loadtest/](loadtest/README.md)). Live (2026-12-12): HPA 2 → 6 pods in 45 s (HPA events 19:53:23 → 19:54:08), back to 2 after the 300 s window; the ASG did **not** add a node (node CPU 36-44 % < 60 %), see §5 |
| rpo | 15 min | streaming replica + `pg-backup.timer` and `ebs-snapshot.timer` every 15 min (`backup_interval_minutes = var.rpo_minutes`, [main.tf](terraform/main.tf)); [ADR-003](docs/adr/0003-backups-rpo-15-min.md) |
| rto | 30 min | [restore-test.sh](terraform/modules/database/scripts/restore-test.sh) PASS/FAIL against 30 min; [failover.sh](terraform/modules/database/scripts/failover.sh) timing. Measured: restore **3 s** (near-empty DB, see §7) in [db-08-restore-test.txt](evidence/db-08-restore-test.txt); k3s agent failure: service back to 2/2 pods in **≈ 3 min** ([drill-02-cluster-watch.txt](evidence/drill-02-cluster-watch.txt), §5); DB failover drill not done in the live session (lab time and budget), procedure in §7 |
| monthly_budget_usd | 15 | [COST_LOG.md](COST_LOG.md): ~$0.73 spent after 4 sessions (own estimate; ~$1.19 if pending KMS keys are billed); lab counter **$0.2 of $50** at the start of session 4 ([cost-01-lab-counter-2026-12-12.png](evidence/cost-01-lab-counter-2026-12-12.png)); budget alert attempt not done in the live session (lab time and budget), see §12 |
| db_engine | postgresql | PostgreSQL 17 on EC2: primary 10.204.20.10 (1a) + replica 10.204.21.10 (1b) ([database/main.tf](terraform/modules/database/main.tf)) |
| clickhouse_required | no | not deployed (`clickhouse_required = false`) |
| cluster | k3s-on-autoscaled-vms | k3s v1.37.3: server (tainted) + agent ASG `ci-aibol-amantai-2384-asg-k3s-agents` min 2 / desired 2 / max 4 in 1a + 1b ([k3s.tf](terraform/modules/compute/k3s.tf)); live: [k8s-02-nodes.txt](evidence/k8s-02-nodes.txt) |
| hpa_cpu_target | 50 | [50-hpa.yaml](k8s/50-hpa.yaml): CPU 50 %, min 2, max 6; live `cpu: 4%/50%` at idle ([k8s-06-workload.txt](evidence/k8s-06-workload.txt)), 2 → 6 under load ([load-02-hpa-watch.txt](evidence/load-02-hpa-watch.txt)) |
| password_min_length | 13 | DB: `credcheck.password_min_length = 13` ([bootstrap-db.sh](terraform/modules/database/scripts/bootstrap-db.sh)); app: `PASSWORD_MIN_LENGTH` default 13 ([security.py](app/security.py)); CI: [test_password_policy.py](tests/test_password_policy.py). Live DB evidence: [db-05-demo.txt](evidence/db-05-demo.txt) |
| password_require_symbol | no | DB: `credcheck.password_min_special = 0`; app: `PASSWORD_REQUIRE_SYMBOL=false`; CI test; generated passwords have no symbols |
| alert_cpu_pct | 70 | CloudWatch alarms `cpu-high-{k3s-agents,k3s-server,db-primary,db-replica}`, threshold 70.0 ([alarms.tf](terraform/modules/monitoring/alarms.tf)); live list: [mon-02-alarms.txt](evidence/mon-02-alarms.txt) |
| alert_5xx_per_min | 10 | CloudWatch alarm `5xx-per-minute`, threshold 10.0 per 1 min ([alarms.tf](terraform/modules/monitoring/alarms.tf)); live list: [mon-02-alarms.txt](evidence/mon-02-alarms.txt) |
| backup_retention_days | 14 | S3 lifecycle: `backups/` expire after 14 d, noncurrent versions after 14 d ([storage/main.tf](terraform/modules/storage/main.tf)); `ebs-snapshot.sh` deletes snapshots older than 14 d ([ebs-snapshot.sh](terraform/modules/database/scripts/ebs-snapshot.sh)). Evidence: lifecycle [st-02-lifecycle.json](evidence/st-02-lifecycle.json), snapshot tag `RetentionDays=14` [db-07-snapshots.json](evidence/db-07-snapshots.json) |

## 2. Architecture

### 2.1 Diagram
![Architecture](docs/architecture.png)

File: [docs/architecture.png](docs/architecture.png). The diagram shows the final build of session 4: two zones,
three subnet tiers, the ALB → NodePort 30080 → k3s agents path, PostgreSQL 17 primary + streaming replica, backups
as `pg_dump` every 15 min plus EBS snapshots (there is **no** WAL archiving, see ADR-003), the CI/CD gates, and the
managed services (Secrets Manager + KMS, CloudWatch, SNS, SSM, S3, ECR). The budget box says "alert not enabled",
because the budget resource was not created (§12).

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
| Kubernetes control plane and nodes (k3s on EC2) | nothing (not EKS) | **us**: k3s install and version pinning, node join (token from Secrets Manager), node OS, cleanup of dead nodes (`k8s-metrics.sh`), workload security (§4). With EKS, AWS would run the control plane |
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
- **Finding (fixed in code, live re-check pending)**: the same `ss -tulpn` output shows **port 22 listening** (`ssh.socket`, enabled by default in
  Ubuntu 24.04). It is not reachable: no SG or NACL rule allows 22, and there is no key pair. Still, an unused
  listener should be off. **Fixed in code** in step 4: `systemctl disable --now` + `mask` of `ssh.socket` /
  `ssh.service` in the DB and k3s bootstrap. The live re-check (`db-12-ssh-socket.txt`) was **not** captured in
  session 4.
- The live proof that port 22 is closed and that `unattended-upgrades` is active was not done in the live session
  (lab time and budget); the claims rest on the bootstrap code, and the check commands are listed in
  EVIDENCE_TODO.md.

### Kubernetes cluster (live, session 4, 2026-12-12)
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

**Live evidence (session 4, 2026-12-12)**, all `kubectl` through SSM Run Command on the server:
- [k8s-01-bootstrap.txt](evidence/k8s-01-bootstrap.txt): `bootstrap finished: role=server` and `role=agent`.
- [k8s-02-nodes.txt](evidence/k8s-02-nodes.txt): 3 nodes Ready, k3s v1.37.3, no external IPs. Server
  `ip-10-204-10-10` (1a) with taint `CriticalAddonsOnly=true:NoSchedule`, agents in us-east-1a and us-east-1b.
- [k8s-03-system-pods.txt](evidence/k8s-03-system-pods.txt): coredns, metrics-server, 2 × traefik Running,
  `--field-selector=status.phase=Pending` → *No resources found*.
- [compute-01-instances-running.png](evidence/compute-01-instances-running.png): EC2 console, running instances of
  the session.
- ECR console: [k8s-04-ecr.png](evidence/k8s-04-ecr.png) (repository and images),
  [k8s-04b-ecr-scan-console.png](evidence/k8s-04b-ecr-scan-console.png) (scan result of the `linux/amd64`
  manifest), [k8s-04c-ecr-index-no-scan.png](evidence/k8s-04c-ecr-index-no-scan.png) (the OCI index itself has no
  scan, see §9).
- [k8s-05-deploy.txt](evidence/k8s-05-deploy.txt): first `deploy.sh e792fc7…`: Secret from Secrets Manager,
  manifests applied, `deployment "campus-app" successfully rolled out` in 21 s.
- [k8s-06-workload.txt](evidence/k8s-06-workload.txt): Deployment 2/2, one pod per zone (1a / 1b), both
  topology spread constraints, probes `/healthz` / `/readyz`, HPA `cpu: 4%/50%` min 2 max 6, PDB minAvailable 1.
- [k8s-07-pod-security.txt](evidence/k8s-07-pod-security.txt): `runAsNonRoot`, uid/gid 10001, seccomp
  RuntimeDefault, `allowPrivilegeEscalation: false`, `capabilities.drop: [ALL]`, `readOnlyRootFilesystem`
  (`touch /should-fail` → *Read-only file system*), `automountServiceAccountToken: false`, requests/limits as above.
- [k8s-08-secret.txt](evidence/k8s-08-secret.txt): §8.
- Rollout history and the automatic rollback: §9.

**Two bugs found only on the live run (fixed, commit `775de70`):**
1. **Agents never started.** Every ASG launch was cancelled with `Client.InvalidKMSKey.InvalidState`
   ([apply-04-apply-resume.txt](evidence/apply-04-apply-resume.txt), console
   [k8s-asg-kms-error.png](evidence/k8s-asg-kms-error.png)). The agents' root disks are encrypted with our CMK, and
   EC2 Auto Scaling launches them as its service-linked role `AWSServiceRoleForAutoScaling`. A service-linked role
   cannot get key access through IAM, and the default key policy only delegates to IAM. The DB nodes and the k3s
   server were not affected, because Terraform launches them directly with the lab user. Fix: an explicit
   `aws_kms_key_policy` ([kms.tf](terraform/modules/security/kms.tf)): the default root statement, plus key use and
   `kms:CreateGrant` (only with `kms:GrantIsForAWSResource = true`) for that role. `kms_key_arn` now depends on the
   policy, so the ASG cannot start before it exists. After the fix both agents were InService in 20 s
   ([apply-06-apply-kms-fix.txt](evidence/apply-06-apply-kms-fix.txt),
   [apply-07-asg-kms-fix.txt](evidence/apply-07-asg-kms-fix.txt)).
2. **First deploy failed** with `The Namespace "campus" is invalid: … "${PREFIX}"`
   ([k8s-05a-deploy-failed-namespace.txt](evidence/k8s-05a-deploy-failed-namespace.txt)): `deploy.sh` applied
   `00-namespace.yaml` before `envsubst`. Fix: render it with `envsubst '${PREFIX}'` first
   ([deploy.sh](terraform/modules/compute/scripts/deploy.sh)). No other manifest was applied unrendered.

The pod-delete and node-failure drills are in §5. A whole-zone failure test was not done in the live session (lab time and budget); the design (2 zones, topology spread, ASG in both app subnets) is described above.

## 5. Load balancing and auto scaling
Code: [`terraform/modules/compute/alb.tf`](terraform/modules/compute/alb.tf). Run live in session 4 (2026-12-12).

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

### Live checks (session 4)
- [lb-01-target-health.txt](evidence/lb-01-target-health.txt): ALB `internet-facing`, `active`, in us-east-1a +
  us-east-1b; target group health check `/readyz` on port 30080, matcher 200; **both agents `healthy`**.
- [lb-03-http-redirect.txt](evidence/lb-03-http-redirect.txt): `curl -I http://<alb>/` → `301 Moved Permanently`,
  `Location: https://…:443/`.
- [lb-04-https.txt](evidence/lb-04-https.txt): `/readyz` → 200 `{"ready":true,"checks":{"db":true,"storage":true}}`,
  `/healthz` → 200, `/info` → 200 with `git_sha`; **TLSv1.3** (`TLS_AES_128_GCM_SHA256`); certificate
  self-signed, CN = the ALB DNS name, O = the prefix, valid until 2027-01-11 (`Verify return code: 18`, expected,
  ADR-006). The `/info` and `/` pages print `APP_OWNER`, which contains the student ID; it is redacted in the
  evidence files.
- Console screenshots: [lb-01b-target-group-console.png](evidence/lb-01b-target-group-console.png) (target group),
  [lb-02-listeners.png](evidence/lb-02-listeners.png) (listeners 80 / 443),
  [lb-02a-network-mapping.png](evidence/lb-02a-network-mapping.png) (network mapping, 2 zones),
  [lb-05-acm.png](evidence/lb-05-acm.png) (imported certificate in ACM).

### Load test (session 4)
The steady mix script was not used. For a clear HPA test we used
[loadtest/stepped-root.js](loadtest/stepped-root.js): only `GET /`, no sleep, stepped VUs 0 → 30 → 60 → 120, hold
120 VU for 2 min, ramp down; 7 min in total. It ran from the student's laptop in Docker (`grafana/k6`, k6 v2.4.0).

| Result | Value | Evidence |
|---|---|---|
| Requests / rate | 139 369 requests, **332 req/s** average | [load-01-k6.txt](evidence/load-01-k6.txt), [load-01-k6-summary.json](evidence/load-01-k6-summary.json) |
| Latency (client side, incl. ~0.2 s network to us-east-1) | p50 206 ms, **p95 287 ms**, p99 516 ms, max 4.26 s | same |
| Errors | **0.00 %** (0 of 139 369); both thresholds (errors < 1 %, p95 < 1500 ms) passed | same |
| HPA | 19:53:23 → 3, 19:53:38 → 4, 19:53:53 → 5, **19:54:08 → 6 (max)**; CPU up to 174 % of request; **20:03:53 → 2** (`All metrics below target`), 5 min 12 s after the load ended = the 300 s window | [load-02-hpa-watch.txt](evidence/load-02-hpa-watch.txt) (30 s snapshots + HPA events), [load-05b-hpa-pods.png](evidence/load-05b-hpa-pods.png) |
| Pod placement | 6 pods, 3 in us-east-1a + 3 in us-east-1b, none Pending | same |
| Pod / node CPU at peak | ~160 m per pod (limit 500 m); agents **36 % and 44 %** | [load-03-top.txt](evidence/load-03-top.txt) |
| ASG | **no scale-out**: desired / in service stayed 2 / 2 | [load-04-nodes.txt](evidence/load-04-nodes.txt), [load-04-asg-activity.png](evidence/load-04-asg-activity.png) |
| Dashboard for the test window | CloudWatch dashboard | [load-05-dashboard.png](evidence/load-05-dashboard.png) |

**Honest reading:**
- The HPA works as designed. It shows more than 100 % because it measures against the 100 m request, and the pod
  limit is 500 m.
- **The ASG did not scale out.** Its target is 60 % average CPU, and the agents peaked at 36-44 %. The limit was
  the load generator: one laptop with ~0.2 s round-trip time and 120 VUs gives ~330 req/s, and each pod used only
  ~160 m of its 500 m limit. Node scaling is configured ([alb.tf](terraform/modules/compute/alb.tf), policy
  `agents_cpu`) but was **not demonstrated** under load. Showing it needs a load generator inside AWS or a heavier
  endpoint. The ASG replacement of a failed node *was* shown (below).

### Self-healing drills (session 4)
**Pod delete** ([drill-00-pod-delete.txt](evidence/drill-00-pod-delete.txt)): one app pod deleted at 15:44:23 UTC;
the ReplicaSet started a new one and the Deployment was **2/2 Ready again after 8.6 s**. The client loop saw one
502 at that moment.

**Agent node failure** (us-east-1a agent terminated through the ASG,
`terminate-instance-in-auto-scaling-group --no-should-decrement-desired-capacity`), with `GET /` through the ALB
every 0.5 s:

| Event (local time UTC+5) | Time | From t0 | Evidence |
|---|---|---|---|
| t0: agent `i-09a3992d0a8fd8cc1` terminated, old target `draining`, ASG launches `i-040624ad86ab2f5e7` (1a) | 20:45:40 | 0 | [drill-04-terminate.txt](evidence/drill-04-terminate.txt), [drill-03-asg-tg.txt](evidence/drill-03-asg-tg.txt) |
| first client error | 20:46:14 | 34 s | [drill-01-curl-loop.txt](evidence/drill-01-curl-loop.txt) |
| new node `ip-10-204-10-171` Ready, new target `healthy` | 20:46:58 | 1 min 17 s | [drill-02-cluster-watch.txt](evidence/drill-02-cluster-watch.txt), drill-03 |
| last client error | 20:46:59 | 1 min 19 s | drill-01 |
| old node NotReady, then deleted by `k8s-metrics.sh` | 20:47:14 → 20:47:44 | ~2 min | drill-02 |
| pod recreated on the new node, **2/2 Ready, one pod per zone** | 20:48:43 | **≈ 3 min** | drill-02 |

**Client view:** 996 requests, 984 × 200, 5 × 502, 7 × timeout (5 s), so an **error rate of 1.2 %**, all within
20:46:14-20:47:00. The longest gap between two 200 responses was **16.4 s**. Outside that window the ALB answered
200 from the pod in us-east-1b. **RTO for an agent failure ≈ 3 min** (target 30 min).
Console view: [drill-04-asg-activity.png](evidence/drill-04-asg-activity.png) (ASG activity: terminate + launch),
[drill-05-tg-targets.png](evidence/drill-05-tg-targets.png) (target group targets).

**Why there were errors, and how to remove them:**
- The 502s: the ASG terminated the instance at once, while the ALB still had requests in flight to it.
- The timeouts: for ~40 s, until k3s marked the dead node NotReady, the Service still sent part of the traffic to
  the pod on that node.
- Improvements (not implemented): an ASG lifecycle hook that runs `kubectl drain` before termination; Traefik
  retries; a shorter node-monitor grace period.
- Pods do not move back to balance the zones by themselves (no descheduler). Here the replacement pod landed in
  1a, because that is where capacity was missing.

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

- Console screenshots:
  - [st-06-bucket.png](evidence/st-06-bucket.png): bucket objects (`backups/`, `scripts/`);
  - [st-07-permissions-console.png](evidence/st-07-permissions-console.png): Block all public access On + TLS-only policy;
  - [st-08-properties-console.png](evidence/st-08-properties-console.png): versioning Enabled, tags;
  - [st-09-lifecycle-console.png](evidence/st-09-lifecycle-console.png): 3 lifecycle rules Enabled.
- Access tests (session 4, 2026-12-12):
  - [st-03-public-denied.txt](evidence/st-03-public-denied.txt): an uploaded object and the bucket listing,
    requested anonymously over HTTPS → **403 AccessDenied**;
  - [st-04-http-denied.txt](evidence/st-04-http-denied.txt): `aws s3 ls` with an `http://` endpoint →
    *AccessDenied … with an explicit deny in a resource-based policy* (the `aws:SecureTransport` deny); the same
    listing over HTTPS works;
  - [st-05-versions.txt](evidence/st-05-versions.txt): two uploads of `items/t.txt` → two versions, `IsLatest`
    True / False.

Not yet:
- Presigned URLs (code done in step 4, [app/storage.py](app/storage.py)):
  - with `STORAGE_BACKEND=s3`, `GET /api/items/{id}/attachment` answers **307** to a SigV4 presigned S3 URL,
    valid **300 s** (`PRESIGN_EXPIRES_SECONDS`, capped at 3600);
  - `GET …/attachment/url` returns the link as JSON;
  - the bucket stays private;
  - unit tests check the signature, expiry, cap and header-safe file names ([tests/test_presign.py](tests/test_presign.py)).
- The live check of the link (200, then 403 *Request has expired* after 5 min, `k8s-11`) was not done in the live session (lab time and budget); the
  behaviour is covered by the unit tests above.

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
- Session 4 (2026-12-12): **11 snapshots** of the data disk, one every ~15 min from 18:31 to 21:00 local time
  ([db-15-s3-backups-2026-12-12.txt](evidence/db-15-s3-backups-2026-12-12.txt)). `terraform destroy` does not
  delete them (they are not Terraform resources), so they were removed in the same session with
  [cleanup-db-snapshots.sh](scripts/cleanup-db-snapshots.sh) `--delete` (filter: tags `Project` **and**
  `CreatedBy=ebs-snapshot.sh`); 0 left afterwards ([destroy-03-teardown-check.txt](evidence/destroy-03-teardown-check.txt)).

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
monitoring (step 6, live in session 4): `db-metrics.sh` publishes `ReplicationLagSeconds` and `ReplicasStreaming`
to the `CampusPlatform` namespace ([mon-08-custom-metrics.txt](evidence/mon-08-custom-metrics.txt)); alarm
`db-replication-lag` (> 60 s for 3 min, or no data) was `OK` ([mon-02-alarms.txt](evidence/mon-02-alarms.txt)).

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
- App endpoint on the live cluster, through the ALB ([db-13-check-password-api.txt](evidence/db-13-check-password-api.txt)):
  9 and 12 characters → `ok: false` (`min_length: false`); 19 characters without upper case → `ok: false`;
  19 characters with upper/lower/digit and **no symbol** → `ok: true`; 22 characters with a symbol → `ok: true`.
  The response always reports `min_length: 13, require_symbol: false`. Test password literals are not repeated in
  this report; they are listed in db-13 as `test input: …` lines (the request body format is in its header).
  CI step: [db-12-password-ci.png](evidence/db-12-password-ci.png).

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
- Session 4 (2026-12-12), captured before destroy: **11 dumps** in `backups/campus/` (18:30, 18:46, 19:00, … 21:00
  local time, i.e. every ~15 min for 2.5 h) and 11 EBS snapshots on the same schedule
  ([db-15-s3-backups-2026-12-12.txt](evidence/db-15-s3-backups-2026-12-12.txt)). The longest interval between two
  dumps was 16 min 8 s (18:30:07 → 18:46:15), i.e. ~1 min over 15 min for the logical backup alone (timer jitter
  + dump time). The streaming replica keeps the practical RPO in seconds; the dump is the fallback if both DB
  nodes are lost.

### Restore test ([restore-test.sh](terraform/modules/database/scripts/restore-test.sh))
Newest dump from S3 → fresh database `campus_restore_test` → row count and newest row compared with the live DB
→ total time against RTO 30 min → PASS/FAIL. Log in `/var/log/campus-db/`.

**Measured (2026-12-09)**: download 2 s + restore 1 s = **3 s total**, RTO 1800 s → **PASS**. Data check: 1 row
in both, newest restored row = `Demo startup` ([db-08-restore-test.txt](evidence/db-08-restore-test.txt)).

**Caveat**: the database held one row (5 KB dump), so 3 s says the procedure works, not how long a real
restore takes. Restore time grows with data size. A meaningful number needs a seeded DB (e.g. 100k rows); that re-run was not done in the live session (lab time and budget). Also, this test restores the *logical* dump. Restoring the EBS snapshot (new volume →
attach → start PostgreSQL) was not timed.

### Failover drill ([failover.sh](terraform/modules/database/scripts/failover.sh))
1. Stop the primary instance (`aws ec2 stop-instances`), note t0.
2. On the replica: `failover.sh`. It refuses while the old primary still answers (split brain). It shows the
   replay lag (data loss), runs `pg_promote()` and times it, and re-tags the node `DbRole=primary`.
3. Point the app's `DB_HOST` to 10.204.21.10 (ConfigMap + rollout, k8s step) and note t1 when `/readyz` = 200.
4. RTO = t1 − t0 (target < 30 min); RPO = replay lag (seconds).
**The failover drill was not done in the live session (lab time and budget)**, so there are no measured RTO/RPO values for it; the procedure and
the script are described above. In session 4 there was no time left for it after steps 4-6 and the node drill. After the drill, the old primary is rebuilt as a replica (lab: destroy/apply;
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
for admin, app_ro, app_rw, replicator). Pods (session 4, [k8s-08-secret.txt](evidence/k8s-08-secret.txt)): Secret
`campus-app-secrets` (type Opaque) holds only the keys `db_password` and `secret_key` (values not printed, sizes
only); in the pod they are files in `/run/secrets/campus`, mode `-r--r----- root app` (0440); the container env
has only the `*_FILE` paths, no secret values.
Console: [sec-01-secrets-list.png](evidence/sec-01-secrets-list.png): the 6 secrets (names and descriptions only, no
values); [sec-02-kms.png](evidence/sec-02-kms.png): the customer-managed key `ci-aibol-amantai-2384`, Enabled.
- Key rotation: [sec-02b-kms-rotation.txt](evidence/sec-02b-kms-rotation.txt): `KeyRotationEnabled: true`,
  `RotationPeriodInDays: 365` (the CLI needs the key id here, it does not accept the alias).
- Key policy: since session 4 it is explicit ([kms.tf](terraform/modules/security/kms.tf)): the AWS default root
  statement plus the EC2 Auto Scaling service-linked role (needed to launch agents with CMK-encrypted disks, §4).
- Terraform outputs: [sec-03-outputs-no-secrets.txt](evidence/sec-03-outputs-no-secrets.txt): `secret_names` gives
  names only; no output matches `password|result`.
- No IAM resources in the code: [sec-04-no-iam-resources.txt](evidence/sec-04-no-iam-resources.txt) (`git grep`
  for `resource "aws_iam_(role|user|policy|instance_profile|group)"` → no matches; only `LabRole` /
  `LabInstanceProfile` by name).
- LabRole console screenshot (`sec-05-labrole.png`): **not captured**, because the Learner Lab session was already
  closed. The role is used by name only (sec-04 above); the policies it should have in a real account are in
  [docs/iam/k3s-node-policy.json](docs/iam/k3s-node-policy.json) and
  [docs/iam/db-node-policy.json](docs/iam/db-node-policy.json).
- The AWS account number visible in console screenshots is not a secret; the Learner Lab account and its
  credentials are temporary and the lab is closed.

### Where secrets are NOT
- Not in git: `terraform.tfvars` has no secrets. Before each commit, the staged files are checked by a pattern
  scan (AWS key IDs, session tokens, private keys, the student ID, state/plan files) and, since session 4, by
  gitleaks `dir` on exactly those files. gitleaks also runs over the full history in CI on every push (green in
  run [#16](https://github.com/Aibolll/css4005-final/actions/runs/48990771354)).
- Found in session 4: a named plan file (`terraform/tfplan-destroy`) was **not** ignored, because `.gitignore`
  only had `tfplan` and `*.tfplan`. A plan contains a snapshot of the state, including the generated passwords.
  It was caught by the pre-commit check, deleted, and `.gitignore` now also has `tfplan-*` (commit `65e3f4e`).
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

### Full pipeline (run live with deploy in session 4, 2026-12-12)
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
push/deploy are skipped. A separate least-privilege policy for the CI deploy identity was not written; `docs/iam/` holds only the node policies.

Verified without the cloud (2026-12-11):
- actionlint (incl. shellcheck) on the workflow: clean;
- the local Trivy config/image gates exit 0 ([sec-07](evidence/sec-07-trivy-config-local.txt),
  [sec-08](evidence/sec-08-trivy-image-local.txt));
- gitleaks: no leaks ([sec-06](evidence/sec-06-gitleaks-local.txt));
- kubeconform: 13 resources valid.

### Live runs (session 4)
Before CI, the first image (`e792fc7…`) was built and pushed from the laptop with the lab credentials and deployed
with `deploy.sh` through SSM (§4, [k8s-05-deploy.txt](evidence/k8s-05-deploy.txt)). Then:

| Run | Trigger | Result | What it shows | Evidence |
|---|---|---|---|---|
| [#16](https://github.com/Aibolll/css4005-final/actions/runs/48990771354) | push `775de70` | **success**, 2 min 31 s | test, terraform, gitleaks, iac-scan → build (Trivy, push tag = full SHA) → deploy (SSM `deploy.sh`, rollout, smoke); rollback skipped. Cluster: rollout history rev 2 = `775de70…`, `/info.git_sha` = `775de70…`, SSM command `ci-aibol-amantai-2384 ci` = Success | [ci-07-deploy-log.txt](evidence/ci-07-deploy-log.txt); [ci-04-green-pipeline.png](evidence/ci-04-green-pipeline.png), [ci-04b-deploy-steps.png](evidence/ci-04b-deploy-steps.png), [ci-05-trivy-gitleaks-logs.png](evidence/ci-05-trivy-gitleaks-logs.png), [ci-05a-build-steps.png](evidence/ci-05a-build-steps.png), [ci-05b-iac-scan-steps.png](evidence/ci-05b-iac-scan-steps.png), [ci-06-ecr-sha-tag.png](evidence/ci-06-ecr-sha-tag.png), [ci-06b-ecr-first-push.png](evidence/ci-06b-ecr-first-push.png) |
| #17 | workflow_dispatch | cancelled | Cancelled manually by the student (workflow_dispatch started by mistake) | — |
| #18 | workflow_dispatch `deploy`, `image_tag=doesnotexist`, `rollout_timeout=90s` | **failure (by design)** | the new ReplicaSet created 1 pod (ImagePullBackOff), `maxUnavailable: 0` kept both old pods serving; after 90 s `deploy.sh` ran `rollout undo`. Afterwards: history `1, 3 (doesnotexist), 4 (775de70)`; Kubernetes renumbers the restored revision 2 as 4; image `775de70…`; the 2 old pods untouched (age 16 min), 1a + 1b; `/info` 200 with `git_sha` `775de70…` | [ci-08-rollback-state.txt](evidence/ci-08-rollback-state.txt); [ci-09-auto-rollback.png](evidence/ci-09-auto-rollback.png), [ci-09b-auto-rollback-log.png](evidence/ci-09b-auto-rollback-log.png), [ci-09c-auto-rollback-start.png](evidence/ci-09c-auto-rollback-start.png) |
| [#19](https://github.com/Aibolll/css4005-final/actions/runs/48997908518) | push `65e3f4e` (evidence only, after `terraform destroy`) | **success**, 1 min 42 s | test, terraform, gitleaks, iac-scan, build green; deploy and rollback **skipped**. The AWS secrets and the `DEPLOY_ENABLED` variable had been removed from GitHub before this push, so no deploy was attempted. Not a deploy demonstration (the platform was already destroyed). build: checkout, tag calculation, image build and Trivy image gate (HIGH/CRITICAL) passed; the AWS credentials and Push to ECR steps were skipped (AWS secrets had been removed before the push); deploy and rollback were skipped. | [ci-11-run19-deploy-skipped.png](evidence/ci-11-run19-deploy-skipped.png); [ci-11b-run19-build-skipped.png](evidence/ci-11b-run19-build-skipped.png) |

The ECR scan on push needs a note: the laptop's Docker 29 pushes an **OCI image index** (image + provenance
attestation). BASIC scanning does not scan an index, so the scan exists on the `linux/amd64` manifest inside it,
not on the tag ([k8s-04-ecr-scan.txt](evidence/k8s-04-ecr-scan.txt)): **0 CRITICAL, 5 HIGH, 2 MEDIUM**. The repo is
`IMMUTABLE`, scan on push on, KMS encryption.

Not done yet: a run that a gate blocked (e.g. a branch with `privileged: true` → `iac-scan` red) and a manual
`action=rollback` run: both were not done in the live session (lab time and budget); the workflow inputs are described above. After the session the three AWS secrets and the `DEPLOY_ENABLED` variable were
removed from GitHub (before the push of run #19): [ci-10-secrets-removed.png](evidence/ci-10-secrets-removed.png),
[ci-10b-variables-removed.png](evidence/ci-10b-variables-removed.png). Run history after session 4:
[ci-12-run-history.png](evidence/ci-12-run-history.png).

## 10. Security checks: findings table
Steps 1-6 (local scans, CI runs and the live session 4). Rows marked TODO are still open.

**Gate policy (decided 2026-12-11):** Trivy config and Trivy image both run with `--severity HIGH,CRITICAL --exit-code 1`,
so any HIGH or CRITICAL fails the build. Accepted findings are listed by ID with a reason in [`.trivyignore`](.trivyignore);
a new HIGH that is not listed there fails CI. The image scan adds `--ignore-unfixed`: a CVE with no patched package
cannot be fixed by us, and blocking on it would block every deploy; it is reported, not gated.

| Check | Tool | Finding | Severity | Status (fixed / accepted + why) |
|---|---|---|---|---|
| Secret scan | gitleaks v8.30.1 | full git history (HEAD `ce1f4b6`, 10 commits; gitleaks reports 9 scanned): **no leaks found** ([sec-06-gitleaks-local.txt](evidence/sec-06-gitleaks-local.txt), run locally in Docker on 2026-12-11) | n/a | **pass**; gitleaks in CI on every push: green in run [#16](https://github.com/Aibolll/css4005-final/actions/runs/48990771354) |
| Secret scan (session 4 files) | gitleaks `dir` (Docker) before commit | 1 hit `generic-api-key` in `evidence/db-13-check-password-api.txt`: a 12-character test password in the request body (literal not repeated here, see the header of db-13), an input that the API must reject | n/a (false positive) | **fixed** in the evidence format (`test input: …`, the request body is described once in the header) instead of a `.gitleaksignore` entry, whose git fingerprint would need the commit SHA; re-scan: no leaks |
| Plan file not ignored | manual pre-commit check | `terraform/tfplan-destroy` matched neither `tfplan` nor `*.tfplan`; plan files contain state with generated passwords | medium | **fixed**: file deleted, `.gitignore` + `tfplan-*` (commit `65e3f4e`); it was never committed |
| Image scan | Trivy 0.77.0 (local, 2026-12-11) | image built from the Dockerfile (Debian 13 slim + Python deps): **0 CRITICAL, 0 HIGH with a fix available**; 47 HIGH in Debian base packages (util-linux, ncurses, systemd libs, perl-base, sqlite…) have **no fixed version** yet; Python packages: 0 ([sec-08-trivy-image-local.txt](evidence/sec-08-trivy-image-local.txt)) | high (unfixed) | **pass** for the gate; the unfixed ones are **accepted**: no patched package exists, a rebuild picks the fix up as soon as Debian ships it (`--ignore-unfixed`); CI Trivy image gate passed in run #16 |
| Image scan (registry) | ECR BASIC scan on push (session 4) | image `e792fc7…`, `linux/amd64` manifest: **0 CRITICAL, 5 HIGH, 2 MEDIUM** ([k8s-04-ecr-scan.txt](evidence/k8s-04-ecr-scan.txt)). It differs from Trivy (other scanner and vulnerability data); the scan is attached to the manifest, not to the tag, because Docker pushed an OCI index | high | **accepted** for now, same reasoning as the Trivy row (OS packages of the base image); the evidence holds the counts only, the individual IDs were not exported |
| KMS key policy | live apply (session 4) | the ASG service-linked role could not use the CMK → every agent launch failed (`Client.InvalidKMSKey.InvalidState`) | high (availability) | **fixed**: explicit `aws_kms_key_policy` with least-privilege statements for that role (§4) |
| Deploy script | live deploy (session 4) | `deploy.sh` applied the namespace manifest before `envsubst` → invalid label `${PREFIX}` | medium (availability) | **fixed** (§4) |
| Personal data in the app | manual | `/` and `/info` print `APP_OWNER`, which includes the student ID (template feature, value from tfvars) | low | **accepted**; redacted in every evidence file (`<student-id redacted>`) |
| IaC: KSV-0109 (HIGH) | Trivy config | `k8s/10-configmap.yaml`: "ConfigMap stores secrets" on keys `PASSWORD_MIN_LENGTH` / `PASSWORD_REQUIRE_SYMBOL` | n/a (false positive) | **accepted** (`.trivyignore`): policy values 13 / false, not secrets; real secrets are a Secret from Secrets Manager; the app reads exactly these env names |
| IaC: AWS-0053 (HIGH) | Trivy config | `terraform/modules/compute/alb.tf`: "Load balancer is exposed publicly" | low | **accepted** (`.trivyignore`), design: the ALB is the only public entry (assignment: LB on 80/443); :80 → 301, the ALB reaches nodes only on NodePort 30080 |
| IaC: AWS-0131 (HIGH) | Trivy config | `terraform/modules/database/main.tf`: "Root block device is not encrypted" | n/a (false positive) | **accepted** (`.trivyignore`): the root disk comes from the launch template with `encrypted = true` + our KMS key; Trivy does not follow the template; live proof `evidence/db-02-volumes.txt`; not duplicated on the instance because that can force replacement of a running DB node |
| IaC scan | Trivy 0.77.0 config (local, 2026-12-11) / Checkov | Terraform + k8s + Dockerfile (incl. step 6 monitoring + `k8s/logging`): 0 CRITICAL, 3 HIGH (the three rows above), all accepted; with `.trivyignore` the gate exits 0 ([sec-07-trivy-config-local.txt](evidence/sec-07-trivy-config-local.txt)). **Known gap**: with no `aws_s3_bucket` resource (ADR-004), the S3 bucket checks do not evaluate the bucket; the settings are proven by the API evidence instead (§6) | n/a | **pass**; CI run: Trivy config gate green in #16. Checkov (report-only, soft-fail): 15 failed checks in the visible part of the job log; Passed/Skipped totals not captured. Accepted findings: CKV2_AWS_5 (4: 3 in network: alb, app, db; 1 in netprobe: probe_public, a module that is off by default. Security groups are created in the network module and attached in compute/database, Checkov does not follow cross-module use); CKV2_AWS_57 (6, Secrets Manager rotation needs a Lambda and DB access, not feasible in Learner Lab, passwords are rotated manually); CKV2_AWS_28 (1, no WAF, $15 budget); CKV2_AWS_11 (1, no VPC flow logs, cost and Learner Lab limits); CKV2_AWS_41 (2, DB instances: `aws_instance.db` (modules/database/main.tf, lines 119-148) has no `iam_instance_profile` argument of its own; it gets the profile from its launch template, `iam_instance_profile { name = var.instance_profile_name }` (lines 72-74, = `LabInstanceProfile`). Checkov does not follow the launch template, so this is a false positive); CKV2_AWS_15 (1, the agent ASG uses `health_check_type = "EC2"` with a 300 s grace period (modules/compute/k3s.tf, line 120), on purpose: an ELB health check would replace healthy nodes when `/readyz` fails for app reasons such as the DB being down, so node health is EC2 status and app health is the target group + Kubernetes probes). Trivy config is the blocking gate; Checkov is not. Evidence: [ci-05c-checkov-report.png](evidence/ci-05c-checkov-report.png) |
| IaC: fluent-bit DaemonSet (below gate) | Trivy config | `k8s/logging/30-daemonset.yaml`: KSV-0012 / KSV-0023 / KSV-0125 (MEDIUM: runs as root, hostPath, registry not in Trivy's trusted list), KSV-0020 / 0021 / 0105 (LOW: uid/gid) | medium | **accepted** (below the HIGH gate, not in `.trivyignore`): reading root-owned container logs on the node needs root + hostPath `/var/log` (read-only); no capabilities, no privilege escalation, read-only image FS, own `privileged` namespace; image from the official fluent-bit registry, pinned tag |
| Code lint (security rules) | ruff (bandit S6xx) | S603/S607: subprocess call in `lab_bucket.py` | low | **accepted** with a per-line `noqa` + reason; CI run 48358026359 |
| Password policy | DB + app + CI test | DB rejects 9 and 12 characters and no upper-case; accepts 19 characters without a symbol ([db-05-demo.txt](evidence/db-05-demo.txt)); CI test step; live app endpoint ([db-13-check-password-api.txt](evidence/db-13-check-password-api.txt)) | n/a | **pass** |
| Network review | manual | DB 5432 reachable only from sg-app (net-11/12/13); only 0/0 inbound = ALB 80/443 (net-07) | n/a | **pass** |
| Network review | manual | `ssh.socket` listens on :22 on DB nodes (db-03); not reachable (no SG/NACL rule, no key) | low | **fixed in code** (step 4: `disable --now` + `mask` in the DB and k3s bootstrap); the live re-check (db-12) was not done in the live session (lab time and budget) |
| Storage review | manual | versioning, SSE-KMS, BPA ×4, ACLs off, TLS-only, lifecycle: all present (st-01/02) | n/a | **pass** |
| IAM review | manual | all instances use the broad `LabRole` | medium | **accepted**: lab limitation; least-privilege JSON in [docs/iam/](docs/iam/README.md) |
| TLS | manual | DB replication `sslmode=require`, app → DB `hostssl` + `sslmode=require`; ALB: TLS 1.2/1.3 policy, 80 → 301, **self-signed** certificate (not trusted by browsers) | low | **accepted**: no domain in the lab (ADR-006); live: TLSv1.3, 80 → 301 ([lb-03](evidence/lb-03-http-redirect.txt), [lb-04](evidence/lb-04-https.txt)) |
| LB logging | manual / scanners | ALB access logs off (log delivery needs an SSE-S3 bucket; ours is SSE-KMS) | low | **accepted**: app + Traefik logs go to CloudWatch (step 6) |

## 11. Infrastructure as Code
Modules: `network`, `security`, `storage`, `database`, `netprobe`, `compute` (ECR, k3s, ALB) and `monitoring`;
all applied live (the last two first in session 4, 2026-12-12). `netprobe` is off by default
(`enable_network_probes = false`) and was not created in session 4 (lab limit of 9 instances).
State: local backend, `terraform.tfstate` is .gitignored (it contains generated passwords) and stays on the
student's laptop. Learner Lab wipes resources when the lab is reset, so an S3 backend would be lost together
with them. `terraform fmt`/`validate` were run locally before every apply, and in CI by the `terraform` job on
every push (green in run #16).
Provider: `hashicorp/aws ~> 6.0` (6.75.0 locked in `.terraform.lock.hcl`). **Other provider versions were not tested**
as a fix for the S3 SCP problem (ADR-004 explains why we did not pursue it).

Timings so far: network module, 52 resources. `destroy` took **91 s** (evidence/net-99-destroy.txt). The first network `apply` was
interrupted while it waited for the NAT Gateway. The orphaned NAT was brought back under Terraform with
`terraform import`, and the apply then finished in 18 s. A clean, uninterrupted full-platform
apply timing was not done in the live session (lab time and budget) (see session 4 below).

Session 3 (2026-12-09): the full steps 1-3 stack is 104 resources, **destroy 103 s**
([s2-10-destroy.txt](evidence/s2-10-destroy.txt)), with an empty-account check afterwards
([s2-11-post-destroy-check.txt](evidence/s2-11-post-destroy-check.txt)). The apply is **not** a clean timing. It ran
in several parts (21:06-21:42) because live bugs were fixed in between (S3 SCP, EC2 SG parameter, bootstrap
scripts): see `evidence/s2-00`…`s2-09`. This is honest evidence of iterative fixing, not of reproducibility.

Session 4 (2026-12-12), full platform, **160 resources**. Again **not** a clean apply timing:

| Part | Result | Time | Evidence |
|---|---|---|---|
| plan | 159 to add | — | [apply-01-plan.txt](evidence/apply-01-plan.txt) |
| apply 1 | failed: the bucket's `local-exec` ran `bash` = **WSL bash** (first on PATH in that PowerShell window), which has no `python` and no lab credentials. Workaround, no code change: Git Bash first on PATH for Terraform | 170 s | [apply-02-apply.txt](evidence/apply-02-apply.txt) |
| apply 2 (59 add) | failed after the 10 min ASG capacity timeout: the KMS key policy bug (§4) | 646 s | [apply-03-plan-resume.txt](evidence/apply-03-plan-resume.txt), [apply-04-apply-resume.txt](evidence/apply-04-apply-resume.txt) |
| apply 3 (key policy + ASG, 9 add / 1 replaced) | OK | 56 s | [apply-05-plan-kms-fix.txt](evidence/apply-05-plan-kms-fix.txt), [apply-06-apply-kms-fix.txt](evidence/apply-06-apply-kms-fix.txt) |
| apply 4 (`deploy.sh` S3 object, 1 change) | OK | 9 s | [apply-08-plan-deploy-fix.txt](evidence/apply-08-plan-deploy-fix.txt), [apply-09-apply-deploy-fix.txt](evidence/apply-09-apply-deploy-fix.txt) |
| **destroy** | **160 destroyed** | **282 s** | [destroy-01-plan.txt](evidence/destroy-01-plan.txt), [destroy-02-destroy.txt](evidence/destroy-02-destroy.txt) |

The sum of the successful parts says nothing about a clean run, because the ASG timeout is included. A clean,
uninterrupted apply of the fixed code was not done in the live session (lab time and budget). Lesson for the local setup: the `local-exec`
provisioners assume Git Bash; on Windows, WSL's `bash.exe` must not come first on PATH.

## 12. Monitoring and logging
Code (run live in session 4): [terraform/modules/monitoring/](terraform/modules/monitoring/),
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
deny it. The attempt (`-var enable_budget=true`) was not done in the live session (lab time and budget); spend was tracked in COST_LOG.md and with the lab counter instead.

**Live evidence (session 4):**
- [mon-02-alarms.txt](evidence/mon-02-alarms.txt): **11 alarms**, all `OK` after the load test: 4 × `cpu-high-*`
  (70), `5xx-per-minute` (10), `unhealthy-targets`, `p95-latency` (1 s), `db-replication-lag` (60 s),
  2 × `db-disk-*` (80 %), `app-pods-ready-low` (< 2).
- [mon-07-request-id-query.txt](evidence/mon-07-request-id-query.txt): `curl -i /api/items` → `x-request-id:
  5d46e004bd1646a6` → the saved query `follow-one-request-id` in Logs Insights finds that request: `GET /api/items`,
  200, 9.9 ms, pod `campus-app-56955f869b-k5g6k`, node `ip-10-204-11-60`.
- [mon-08-custom-metrics.txt](evidence/mon-08-custom-metrics.txt): 9 custom metrics in `CampusPlatform`
  (`AppPodsReady`, `AppPodRestarts`, `HpaCurrentReplicas`, `HpaDesiredReplicas`, `HpaCpuUtilization`, `NodesReady`,
  `ReplicationLagSeconds`, `ReplicasStreaming`, `DataDiskUsedPercent`); the `k8s-metrics.timer` runs every minute
  (`metrics: nodes_ready=3 pods_ready=2 … hpa=2/2`).
- [mon-09-fluent-bit.txt](evidence/mon-09-fluent-bit.txt): DaemonSet `fluent-bit` 3/3, one pod per node, creating
  log streams in `/ci-aibol-amantai-2384/cluster`. `kubectl apply` printed a Pod Security warning for its hostPath
  volumes (namespace `logging`); this is expected and accepted in §10.

Console screenshots:
- dashboards: [mon-01-dashboard.png](evidence/mon-01-dashboard.png),
  [mon-01b-dashboard-db.png](evidence/mon-01b-dashboard-db.png), and the load-test window
  [load-05-dashboard.png](evidence/load-05-dashboard.png);
- alarms: [mon-02b-alarms-console.png](evidence/mon-02b-alarms-console.png); SNS topic:
  [mon-05-sns-topic.png](evidence/mon-05-sns-topic.png);
- log groups: [mon-06-log-groups.png](evidence/mon-06-log-groups.png);
- Logs Insights: [mon-07-logs-insights.png](evidence/mon-07-logs-insights.png),
  [mon-07b-logs-insights-like.png](evidence/mon-07b-logs-insights-like.png).

Not done:
- an alarm firing and resolving (scale the app to 0 for ~3 min) was not done in the live session (lab time and budget). The node drill produced 12 failed
  requests in under a minute, and no alarm state change was captured.

## 13. High availability, Well-Architected and cost
- Failure drills:
  - pod delete: back to 2/2 in 8.6 s; agent node failure: replacement node Ready and target healthy in 1 min 17 s,
    pods 2/2 in both zones in **≈ 3 min**, **1.2 %** client errors in a ~45 s window (§5);
  - whole-zone failure and DB failover: not done in the live session (lab time and budget) (§4, §7).
- Well-Architected review: see the six pillars below.
- Cost:
  - our own running log, [COST_LOG.md](COST_LOG.md): ~$0.73 after 4 sessions (session 4: ~3.0 h, ~$0.61), plus at
    worst $0.23 per KMS key pending deletion (2 keys so far → ~$1.19 in the worst case);
  - lab counter: **$0.2 of $50** at the start of session 4
    ([cost-01-lab-counter-2026-12-12.png](evidence/cost-01-lab-counter-2026-12-12.png)); the counter lags 8-12 h,
    so the end-of-session value is TODO(student);
  - 24/7 estimate: see "Cost estimate for 24/7 operation" below; budget alert attempt: not done in the live session
    (lab time and budget).
- Teardown proof so far:
  - session 1: [net-99-teardown-check.txt](evidence/net-99-teardown-check.txt);
  - session 3: [s2-11-post-destroy-check.txt](evidence/s2-11-post-destroy-check.txt): 0 instances, volumes,
    snapshots, NAT, EIP, VPC, LB, secrets; bucket 404; KMS key `PendingDeletion`;
  - session 4: [destroy-03-teardown-check.txt](evidence/destroy-03-teardown-check.txt): 0 instances, VPC, NAT, EIP,
    LB, ASG, volumes, secrets; bucket 404; ECR `RepositoryNotFoundException`; 11 snapshots deleted with the cleanup
    script → 0. Console screenshots: [destroy-04-ec2-empty.png](evidence/destroy-04-ec2-empty.png),
    [destroy-04b-ec2-terminated.png](evidence/destroy-04b-ec2-terminated.png),
    [destroy-05-alb-empty.png](evidence/destroy-05-alb-empty.png),
    [destroy-06-vpc-only-default.png](evidence/destroy-06-vpc-only-default.png),
    [destroy-07-nat-deleted.png](evidence/destroy-07-nat-deleted.png),
    [destroy-08-snapshots-empty.png](evidence/destroy-08-snapshots-empty.png). **The KMS key is left in `PendingDeletion`** until 2026-12-19 (AWS minimum waiting period of
    7 days; it cannot be deleted at once). See the KMS warning in COST_LOG.md.

### Well-Architected review (six pillars)

**Operational excellence.** The whole platform is Terraform modules plus Kubernetes manifests, so one `apply`
rebuilds it and one `destroy` removes 160 resources in 282 s ([destroy-02-destroy.txt](evidence/destroy-02-destroy.txt)).
Every push runs the same gates (test, terraform fmt/validate, gitleaks, IaC scan, build with Trivy), and deploys go
through `deploy.sh` over SSM with `rollout status` and a smoke test (run #16, [ci-07-deploy-log.txt](evidence/ci-07-deploy-log.txt)).
A failed rollout rolls back on its own: run #18 with a missing image tag left the old pods serving
([ci-08-rollback-state.txt](evidence/ci-08-rollback-state.txt)). Two bugs found live in session 4 (the KMS key policy
for the ASG role and the unrendered namespace in `deploy.sh`) were fixed in code, not by hand (§4). Not shown: a manual
rollback run and a clean, uninterrupted apply timing.

**Security.** The network has three tiers in two zones; PostgreSQL accepts 5432 only from the app security group,
with a NACL as a second layer ([net-08-nacl.txt](evidence/net-08-nacl.txt),
[net-12-from-public-probe.txt](evidence/net-12-from-public-probe.txt),
[net-13-from-app-probe.txt](evidence/net-13-from-app-probe.txt)), and only the ALB is public on 80/443
([net-07-no-public-inbound.txt](evidence/net-07-no-public-inbound.txt)). There is no SSH
access (SSM only), secrets live in Secrets Manager under a customer-managed KMS key with automatic key rotation enabled (the secrets themselves are not rotated automatically, see §10 Checkov CKV2_AWS_57)
([sec-02b-kms-rotation.txt](evidence/sec-02b-kms-rotation.txt)), and pods read them from read-only files
([k8s-08-secret.txt](evidence/k8s-08-secret.txt)). Pods run as non-root with a read-only root filesystem and all
capabilities dropped ([k8s-07-pod-security.txt](evidence/k8s-07-pod-security.txt)); the ALB serves TLS 1.3
([lb-04-https.txt](evidence/lb-04-https.txt)); the password policy (min 13, no symbol required) is enforced in the
DB and in the app ([db-05-demo.txt](evidence/db-05-demo.txt), [db-13-check-password-api.txt](evidence/db-13-check-password-api.txt)).
Known gaps: every instance uses the broad `LabRole` (least-privilege JSON in [docs/iam/](docs/iam/README.md)), and the
certificate is self-signed ([ADR-006](docs/adr/0006-self-signed-tls-acm.md)).

**Reliability.** The app runs in two zones with at least 2 pods, zone topology spread and a PodDisruptionBudget
([k8s-06-workload.txt](evidence/k8s-06-workload.txt)). A deleted pod came back in 8.6 s, and a terminated agent node
was replaced by the ASG; pods were 2/2 in both zones again after about 3 min, with 1.2 % failed client requests
during the switch (§5, [drill-01-curl-loop.txt](evidence/drill-01-curl-loop.txt)). The database has a streaming
replica in the other zone ([ADR-002](docs/adr/0002-postgresql-async-replication.md)) and backups every ~15 min
(longest gap between dumps 16 min 8 s, [db-15-s3-backups-2026-12-12.txt](evidence/db-15-s3-backups-2026-12-12.txt));
a restore test passed in 3 s, but on a one-row database ([db-08-restore-test.txt](evidence/db-08-restore-test.txt)).
The DB failover drill and a whole-zone failure were not tested, so the 30 min RTO is shown for the app tier only.

**Performance efficiency.** A 7-minute stepped load test from one laptop reached 332 req/s with p95 287 ms and
0 % errors ([load-01-k6.txt](evidence/load-01-k6.txt)). The HPA (target 50 % CPU) went from 2 to 6 pods in 45 s and
back to 2 after the 300 s window ([load-02-hpa-watch.txt](evidence/load-02-hpa-watch.txt)). Node scaling (ASG
target tracking at 60 % CPU) was **not** exercised: the agents peaked at 36-44 % CPU, because the load generator
was the limit ([load-03-top.txt](evidence/load-03-top.txt), [load-04-nodes.txt](evidence/load-04-nodes.txt)).
Small `t3.small` instances fit this steady traffic pattern.

**Cost optimization.** The variant cap is $15, so the platform exists only during evidence sessions and is
destroyed after each one, with a teardown check ([destroy-03-teardown-check.txt](evidence/destroy-03-teardown-check.txt)).
One NAT Gateway serves both zones ([ADR-001](docs/adr/0001-single-nat-gateway.md)), all instances are `t3.small`,
and detailed EC2 monitoring is off. Our own log puts the spend at about $0.73 after four sessions
([COST_LOG.md](COST_LOG.md)); a 24/7 estimate is in the next subsection. The AWS budget alert was not created
(§12), so spend is tracked by hand and with the lab counter.

**Sustainability.** Resources run only for the hours of a session, which is the biggest saving in energy as well
as money. The instance types are small, the HPA returns to 2 pods when the load ends, and data does not grow
without limit: backups, noncurrent object versions, snapshots and logs are kept for 14 days
([st-02-lifecycle.json](evidence/st-02-lifecycle.json), §12). We did not measure the carbon footprint, and we did
not try Graviton (ARM) instances.

### Cost estimate for 24/7 operation

**This is an estimate**, not a bill and not an AWS Pricing Calculator export. It takes the resources from the code
(`terraform.tfvars` and the module defaults) and AWS list prices for us-east-1, on-demand, looked up on 2026-12-14.
A month is 730 hours. Free tiers are **not** subtracted (the Learner Lab account is not a normal free-tier account).

Resources from the code: 5 × `t3.small` (k3s server, 2 agents at the ASG desired size, DB primary, DB replica);
100 GB gp3 (server root 20 + agent roots 2 × 20 + DB roots 2 × 10 + DB data disks 2 × 10); 1 NAT Gateway with
1 Elastic IP; 1 internet-facing ALB in 2 zones; 2 KMS customer-managed keys (security and monitoring modules);
6 secrets (4 DB roles, app secret key, k3s token); 11 alarms, 9 custom metric names, 1 dashboard; 1 ECR repository.

| Item | Formula | USD / month | Price source |
|---|---|---|---|
| EC2 `t3.small` × 5 | 5 × $0.0208/h × 730 h | 75.92 | [DoiT](https://www.doit.com/compute/spot/us-east-1/t3.small), [Holori](https://calculator.holori.com/aws/ec2/t3.small/us-east-1) (us-east-1 Linux on-demand) |
| EBS gp3, 100 GB | 100 GB × $0.08/GB-month (*) | 8.00 | [AWS EBS pricing](https://aws.amazon.com/ebs/pricing/) (worked example) |
| NAT Gateway, hours | 1 × $0.045/h × 730 h | 32.85 | [AWS VPC pricing](https://aws.amazon.com/vpc/pricing/), [AWS NAT gateway pricing doc](https://docs.aws.amazon.com/vpc/latest/userguide/nat-gateway-pricing.html) |
| Public IPv4 addresses | 3 (NAT EIP + 2 ALB nodes) × $0.005/h × 730 h | 10.95 | [AWS News Blog: public IPv4 charge](https://aws.amazon.com/blogs/aws/new-aws-public-ipv4-address-charge-public-ip-insights/) |
| ALB, hours | 1 × $0.0225/h × 730 h | 16.43 | [AWS ELB pricing](https://aws.amazon.com/elasticloadbalancing/pricing/) (us-east-1 example) |
| ALB, capacity units | assumed 1 LCU × $0.008/LCU-h × 730 h | 5.84 | same |
| KMS keys | 2 × $1/month | 2.00 | [AWS KMS pricing](https://aws.amazon.com/kms/pricing/) |
| Secrets Manager | 6 × $0.40/month | 2.40 | [AWS Secrets Manager pricing](https://aws.amazon.com/secrets-manager/pricing/) |
| CloudWatch alarms | 11 × $0.10/month | 1.10 | [AWS CloudWatch pricing](https://aws.amazon.com/cloudwatch/pricing/) |
| CloudWatch custom metrics | 9 × $0.30/month (each extra dimension value counts as one more metric) | 2.70 | same |
| CloudWatch dashboard | 1 dashboard, within the 3 free ones | 0.00 | same |
| ECR storage | ~0.23 GB (2 images × ~116 MB, [ci-06-ecr-sha-tag.png](evidence/ci-06-ecr-sha-tag.png)) × $0.10/GB-month | 0.02 | [AWS ECR pricing](https://aws.amazon.com/ecr/pricing) |
| **Total, fixed part** | | **≈ 158.21** | |

Not in the total, because they depend on traffic or data volume that we did not measure over a month:
- NAT data processing: $0.045 per GB through the NAT (image pulls, package updates, AWS API calls) (same sources as
  the NAT row);
- CloudWatch Logs ingestion: $0.50 per GB, storage $0.03 per GB-month (CloudWatch pricing page). TODO(student):
  monthly log volume;
- EBS snapshots: $0.05 per GB-month (*) of changed blocks; every 15 min with 14-day retention, but the size of the
  incremental chain was not measured. TODO(student): snapshot storage size;
- S3 Standard storage for the backups and attachments: the price table did not render on the
  [AWS S3 pricing](https://aws.amazon.com/s3/pricing/) page, so the rate is **not verified**. The data is small (each
  dump is a few KB, 14-day lifecycle). TODO(student): S3 Standard price from the Pricing Calculator;
- KMS and Secrets Manager API requests, and the KMS rotation fee ($1 per key for each of the first two rotations).

(*) The gp3 and snapshot rates come from worked examples on the AWS EBS pricing page that do not name the region.
TODO(student): confirm both in the AWS Pricing Calculator for us-east-1.

**Comparison:**
- The fixed part is about **$158 per month**, roughly **10.5 × the $15 variant budget**. The biggest items are EC2
  (48 %), the NAT Gateway (21 %), the ALB with its capacity units (14 %) and the three public IPv4 addresses (7 %).
- Per hour that is $158.21 / 730 ≈ **$0.22/h**, close to our own estimate of ~$0.20/h in [COST_LOG.md](COST_LOG.md).
  So $15 buys about **69 hours** of the full platform.
- The real spend after four sessions is about **$0.73** (own log; the lab counter lags 8-12 h), because the platform
  only ran for the evidence sessions and was destroyed after each one.
- For 24/7 operation within a small budget, the options would be: no NAT Gateway (VPC endpoints for ECR, S3 and SSM,
  or a NAT instance), fewer and smaller nodes (e.g. the k3s server as a `t3.micro`, one agent outside peak hours),
  and Savings Plans or Spot for the agents. None of these were built or tested here.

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
| 1 Variant | **done** (live) | DB failover value in the rto row (step 7); budget attempt (step 8) |
| 2.1 Diagram | partial | fix labels, drop "WAL", match the final build |
| 2.2 Shared responsibility | done | none |
| 2.3 ADRs | 8 written | ADR-005…008 confirmed live in session 4; add the KMS key policy lesson to ADR-005 (step 9) |
| 3 Networking | **done** | none |
| 4 Compute / k8s | **done** (live, session 4) | ssh.socket live re-check (db-12), unattended-upgrades proof, zone failure (step 7) |
| 5 LB / autoscaling | **done** (live) | ASG scale-out under load not demonstrated (load generator limit, explained) |
| 6 Storage | mostly done | presigned URL live check (k8s-11) |
| 7 Database | mostly done | **failover drill** (step 7), seeded restore timing |
| 8 Identity / secrets | mostly done | LabRole screenshot not captured (lab session closed); docs/iam JSON instead |
| 9 CI/CD | mostly done (live) | blocked-by-gate run, manual rollback run |
| 10 Findings | mostly done | the 5 ECR HIGH IDs vs Trivy; Checkov Passed/Skipped totals not captured |
| 11 IaC | partial | clean apply timing (step 8) |
| 12 Monitoring | mostly done (live) | alarm fire/resolve, budget attempt |
| 13 HA / WA / cost | partial | zone + DB drills, WA paragraphs, calculator estimate, end-of-session lab counter |
| 14 Reflection | questions only | written by the student |
