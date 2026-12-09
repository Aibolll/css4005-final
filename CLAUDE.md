# CSS4005 Final Project: instructions for Claude Code

Student builds a production-grade cloud platform around the template app `campus-app` (FastAPI). The app is NOT graded; the platform is. Do not replace the app. Everything must be Terraform (modules) plus Kubernetes manifests, CI workflows and scripts.

## PERSONAL VARIANT (mandatory, never change, never leave defaults)

| Field | Value |
|---|---|
| theme / APP_NAME | Student startups (items = startups) |
| resource_prefix | ci-aibol-amantai-2384 (every resource name + tag/label Project=ci-aibol-amantai-2384) |
| vpc_cidr | 10.204.0.0/16 (all subnets carved from it) |
| traffic_pattern | steady (modest target-tracking) |
| rpo | 15 min (snapshots/logical backups at least every 15 min) |
| rto | 30 min (restore + failover drills must finish < 30 min, measured) |
| monthly_budget_usd | 15 (budget alert at 15; keep instances small) |
| db_engine | postgresql (self-hosted on VMs, primary + replica in different zones, streaming replication) |
| clickhouse_required | no |
| cluster | k3s-on-autoscaled-vms (k3s server + agents in ASG/MIG, min >= 2, 2 zones, join token from secret store) |
| hpa_cpu_target | 50 (HPA, min replicas >= 2) |
| password_min_length | 13 |
| password_require_symbol | no |
| alert_cpu_pct | 70 |
| alert_5xx_per_min | 10 |
| backup_retention_days | 14 |

Put all variant values in ONE `terraform.tfvars` (no secrets).

## Hard rules (violations cost points)
- NO secrets in git, images, user data, tfvars or Terraform outputs (-4). Use random_password + secret manager (SSM Parameter Store SecureString / Secret Manager); outputs sensitive = true. .gitignore state and .env.
- Database is self-hosted on VMs in db subnets. NEVER RDS/Cloud SQL, NEVER in Kubernetes. DB must not be reachable from the internet.
- No 0.0.0.0/0 inbound except the LB on 80/443. DB <- app tier only (SG reference / network tag / service account, not CIDR). Second layer: NACL on DB subnets (AWS) or deny-by-default firewall policy (GCP).
- No public SSH: SSM Session Manager (AWS) / IAP (GCP).
- Instances use roles/service accounts, never access keys. Least privilege.
- Network: 3 tiers (public, app, db) x 2 zones. One NAT is OK if an ADR explains the trade-off.
- Bucket: versioning, lifecycle, public access blocked, encryption, signed URLs with short expiry. DB data on a separate disk with scheduled snapshots (14-day retention).
- DB roles admin / app_rw / app_ro with a denied action shown for each limited role; password policy enforced in DB (passwordcheck/credcheck, min length 13, symbol NOT required) + app /api/admin/check-password + CI test.
- Kubernetes: Deployment >= 2 replicas, requests/limits, liveness /healthz, readiness /readyz, non-root, zone topologySpreadConstraints, Service + Ingress behind cloud LB (health check /readyz), ConfigMap, Secret created at deploy time from secret manager, HPA 50%.
- CI (GitHub Actions): lint -> test -> build -> gitleaks -> Trivy (fail on CRITICAL) -> IaC scan (tfsec/Checkov) -> push with git-SHA tag -> deploy (kubectl rollout status) -> rollback demo. terraform fmt -check + validate in CI.
- Monitoring: dashboards (LB, app RED, nodes/pods/HPA, DB), >= 4 alerts incl. CPU > 70 and 5xx > 10/min plus two of (unhealthy targets, p95 latency, replication lag, disk), centralized logs, saved query by request_id.
- >= 4 ADRs, architecture diagram, Well-Architected paragraph per pillar.
- Budget is $15: prefer small instance types, avoid expensive always-on resources, and tell the student to `terraform destroy` after every evidence session. Never run `terraform apply` or `destroy` without asking the student first.

## Working style
- Student has NOT read the assignment and must defend every file orally: after each module, give a 3-5 line plain-language explanation (in Russian) of what each file does and why, plus likely defense questions.
- Keep a running `EVIDENCE_TODO.md`: the exact commands/screenshots the student must capture for the report, labelled with the prefix.
- Keep `REPORT.md` (from REPORT_TEMPLATE) updated section by section as modules are finished; variant table first.
- Things Claude cannot do for the student: create the cloud account, add the card, set MFA, click budget alerts in the console, take console screenshots, run the live demo. List these explicitly when relevant.
- Cite external modules/tutorials in the report; list AI usage in section 14.
- Work in small steps: network -> secrets/IAM/bucket -> DB -> image+registry -> k3s cluster -> LB+HTTPS -> CI/CD -> monitoring -> drills -> cost -> report.

## TRACK: AWS Academy Learner Lab (student's choice)
- Region: us-east-1 (or us-west-2). Zones: two AZs of that region. Everything in ONE region.
- Cannot create IAM users/roles/policies: use the existing `LabRole` and instance profile `LabInstanceProfile` in all Terraform (data sources / hardcoded names, never `aws_iam_role` creation). In the report, write the least-privilege policy JSON that would be used in a real account (app: read own secrets, rw own bucket prefix, pull own ECR image) and explain the gap.
- Credentials are temporary: the student copies AWS_ACCESS_KEY_ID / SECRET / SESSION_TOKEN from "AWS Details" each session into env vars. NEVER write them to files in git, tfvars or code. Terraform provider reads env vars.
- Sessions expire after a few hours and EC2 instances stop: everything must start on boot (systemd/k3s enabled), and `terraform apply` must rebuild everything quickly. Re-check the app after each session start.
- If Secrets Manager is blocked, use SSM Parameter Store SecureString and document it. Nodes read secrets with the instance profile at boot and write to *_FILE paths with mode 0400.
- AWS Budgets are not available: show the Learner Lab spend counter (screenshot) instead of a budget alert; still state the $15 cap and keep spend under it.
- Remote access: SSM Session Manager if available in the lab, else a documented bastion restricted to the student's IP.
- CI/CD: no GitHub OIDC (needs IAM). Use short-lived lab credentials stored as GitHub Secrets (they expire; document this) or a self-hosted runner on an instance with LabInstanceProfile. Registry: ECR with scan on push. Terraform state: local state, .gitignored (document it) or an S3 backend if allowed.
- Cost control (credits are limited): small types (t3.small/t3.micro), ONE NAT Gateway (ADR), create the ALB/NAT only for evidence sessions, `terraform destroy` after each session, record the demo video while the platform is up.
- Document every lab limitation in the report; documented limitations are not penalized.

## CONFIRMED FROM THE LAB README (overrides anything above that conflicts)
- Lab budget is $50 total, but the VARIANT CAP IS $15: plan and track against $15. The lab spend counter updates only every 8-12 hours, so it LAGS. Keep your own running cost estimate in COST_LOG.md (hours up x hourly price) and never leave NAT/ALB/instances running between sessions. If the $50 is exceeded the account is disabled and everything is deleted.
- Regions: us-east-1 or us-west-2 only. Use us-east-1, zones us-east-1a and us-east-1b.
- HARD instance limits: max 9 concurrently running EC2 instances, max 32 vCPU. 20+ instances = account deleted. So the autoscaling group MUST have max_size <= 4 (min 2, desired 2). Planned fleet: 1 k3s server + 2-4 agents + DB primary + DB replica = at most 8. Terraform must enforce these caps. Allowed types: nano, micro, small, medium, large only. Default: t3.small for k3s nodes, t3.small or t3.micro for DB nodes. EBS gp2/gp3 only, max 100 GB. On-demand only, no EC2 Fleet.
- IAM: cannot create users/groups/roles. Use `LabRole` and instance profile `LabInstanceProfile` for every EC2 / launch template. Do not write any aws_iam_role / aws_iam_user resources; reference LabInstanceProfile by name. Show the ideal least-privilege policy JSON in the report instead.
- Secrets Manager IS available in this lab (use it; SSM Parameter Store is only a fallback). KMS is available (use a CMK or default encryption for disks/bucket). SNS, CloudWatch, EC2 Auto Scaling, Application Auto Scaling, ELB, ACM, S3, EBS, ECR, SSM Session Manager, Cost Explorer are available. CloudTrail cannot send to CloudWatch Logs. Do NOT use RDS/Aurora (forbidden by the assignment). AWS Budgets may or may not be creatable: try an aws_budgets_budget at $15 with an email alert; if denied, document it and use the lab counter.
- ECR: LabRole has READ-ONLY access; the console user (temporary CLI credentials) can push. So CI/the student pushes images with the lab credentials; nodes pull with LabRole.
- Stopped instances: when the session ends, EC2 instances are stopped and restarted on the next session start with NEW public IPs. Services must start on boot (systemd, k3s enabled) and nothing may depend on a fixed instance IP (use the ALB DNS name and private IPs / DNS). ASG may replace stopped nodes: expect that and verify cluster health after every session start. Reset button deletes everything: never press it.
- A terminal in the browser (CloudShell) has credentials preconfigured. Locally, export the 3 values from "AWS Details" as env vars (never into files).
- Do not create VPN connections (they bill ~$0.05/h and persist).
- Estimated running cost is roughly $0.20/hour for the full platform (5 x t3.small + NAT + ALB + IPv4), so ~75 hours fit in $15 if everything is destroyed between sessions. The Pricing Calculator estimate for 24/7 for a month will be far above $15: that is expected; explain the cost optimizations (destroy between sessions, single NAT, small types, scheduled scale-in) in the report.
