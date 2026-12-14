# CSS4005 final project: cloud platform for campus-app (Student startups)

> **CSS4005 Cloud Infrastructure Construction — Final Project (Narxoz University).**
> Assignment: [final-project.pdf](https://weeebdev-edu.github.io/css4005/pdfs/final-project.pdf) · Rubric: [final-project-rubric.pdf](https://weeebdev-edu.github.io/css4005/pdfs/final-project-rubric.pdf) · Report template: [final-project-report-template.pdf](https://weeebdev-edu.github.io/css4005/pdfs/final-project-report-template.pdf) · Free tier guide: [free-tier-guide.pdf](https://weeebdev-edu.github.io/css4005/pdfs/free-tier-guide.pdf)

Variant: prefix `ci-aibol-amantai-2384`, VPC `10.204.0.0/16`, region `us-east-1` (zones 1a and 1b),
AWS Academy Learner Lab.

A production-style platform around the template FastAPI app (items = student startups), built with Terraform
modules and Kubernetes manifests. Three network tiers in two zones, a k3s cluster on an Auto Scaling group behind
an HTTPS Application Load Balancer, self-hosted PostgreSQL 17 (primary + streaming replica) with backups every
15 minutes, secrets in Secrets Manager under a KMS key, a GitHub Actions pipeline with security gates and automatic
rollback, and CloudWatch alarms, dashboards and central logs. Evidenced live in two sessions and destroyed after
each one; what was not tested is stated in the report.

![Architecture](docs/architecture.png)

**Report:** [REPORT.md](REPORT.md) · [REPORT.pdf](REPORT.pdf) · Demo video: TODO(student)

## Repository map

| Path | What it holds |
|---|---|
| `terraform/` | root module, `terraform.tfvars` (all variant values, no secrets), modules `network`, `security`, `storage`, `database`, `compute`, `monitoring`, `netprobe` |
| `k8s/` | namespace, ConfigMap, Deployment, Service, Ingress, HPA, PDB; `k8s/logging/` fluent-bit |
| `app/`, `tests/` | the template app (unchanged in purpose) and its tests |
| `.github/workflows/ci.yml` | test, terraform, gitleaks, IaC scan → build (Trivy) → deploy over SSM, rollback |
| `docs/` | `adr/` (8 ADRs), `iam/` (least-privilege policies for a real account), `architecture.png` |
| `evidence/` | outputs and screenshots referenced by the report |
| `scripts/`, `loadtest/` | snapshot cleanup, manifest rendering, k6 load tests |

## Deploy and destroy (Learner Lab)

Credentials: copy the three values from "AWS Details" into environment variables of the shell (never into files).
On Windows, put Git Bash first on PATH, because the bucket's `local-exec` needs it, not WSL `bash`:

```powershell
$env:PATH = "C:\Program Files\Git\bin;" + $env:PATH
cd terraform
terraform init
terraform plan -out=tfplan
terraform apply tfplan
```

The app image is built and pushed to ECR, then deployed with `deploy.sh` over SSM (by CI when the repository
variable `DEPLOY_ENABLED=true` and the lab credentials are set as GitHub secrets); see REPORT §4 and §9.

Tear down after every session:

```powershell
terraform destroy
bash scripts/cleanup-db-snapshots.sh --delete   # from the repo root: EBS snapshots are not removed by destroy
```

Then remove the AWS secrets and `DEPLOY_ENABLED` from the GitHub repository settings.

## Run the app locally

```bash
cp .env.example .env          # edit the values; never commit .env
docker compose up --build     # app + PostgreSQL on localhost:8000
curl localhost:8000/readyz    # {"ready":true,...}
make venv && make test && make lint
```
