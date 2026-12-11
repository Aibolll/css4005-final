# ADR-007: CI/CD on GitHub Actions: security gates, push with lab credentials, deploy through SSM Run Command

- Status: accepted
- Date: 2026-12-11
- Project: ci-aibol-amantai-2384

## Context

The pipeline must run lint → test → build → gitleaks → Trivy → IaC scan → push with a git-SHA tag →
deploy (`kubectl rollout status`) → rollback.

Learner Lab limits:
- **No IAM**: we cannot create a GitHub OIDC provider or a deploy role.
- **Credentials are temporary**: the voclabs session from "AWS Details" lives a few hours.
- **ECR access**: LabRole is read-only on ECR; the voclabs user can push.
- **Platform lifetime**: the platform exists only during evidence sessions (destroy after each one).
- **k8s API**: the API (6443) of the k3s server is private (ADR-005).

## Decision

1. **Gates on every push and PR**, without AWS credentials:
   - ruff (incl. bandit `S` rules) + pytest, incl. the variant password-policy test;
   - `terraform fmt -check` + `init -backend=false` + `validate`;
   - **gitleaks** over the full history (`fetch-depth: 0`), fail on any leak;
   - **Trivy config** (Terraform, k8s, Dockerfile) and **Trivy image**, both
     `--severity HIGH,CRITICAL --exit-code 1`:
     - accepted findings are listed by ID with a reason in `.trivyignore` (REPORT §10), so any new HIGH fails;
     - the image scan adds `--ignore-unfixed`: a CVE with no patched package is reported, not gated;
   - Checkov is report-only (`--soft-fail`, job summary): a second opinion, not a gate, because without an
     `aws_s3_bucket` resource (ADR-004) several of its checks cannot evaluate correctly;
   - kubeconform on the rendered manifests (`-strict`).
2. **Push**: only on `main` and only when the repository variable `DEPLOY_ENABLED == "true"`.
   - The tag is the full git SHA; the repository has immutable tags, so an existing tag is skipped, not
     overwritten.
   - The ECR basic scan on push is printed to the job summary.
3. **Credentials**: lab credentials are stored as GitHub secrets `AWS_ACCESS_KEY_ID` / `AWS_SECRET_ACCESS_KEY` /
   `AWS_SESSION_TOKEN`. The student refreshes them at the start of each session and sets
   `DEPLOY_ENABLED=true`; after `terraform destroy` the student clears the variable, and the secrets expire anyway.
4. **Deploy**:
   - CI uploads `k8s/` and the node scripts of this commit to the bucket;
   - CI runs, through **SSM Run Command** on the k3s server (found by its `Name` tag):
     `deploy.sh <sha>`, which creates the app Secret from Secrets Manager, renders the manifests, applies them,
     waits for `rollout status` and runs `rollout undo` automatically on failure;
   - CI then smoke-tests through the ALB: `/readyz` = 200 **and** `/info.git_sha` = the new SHA;
   - a failed smoke test triggers `rollback.sh` through SSM, and the run goes red;
   - deploys are serialized (`concurrency: deploy-lab`).
5. **Manual operations** (`workflow_dispatch`):
   - `action=rollback` (optional `revision`);
   - `action=deploy` with an existing `image_tag`, e.g. `doesnotexist` for the auto-rollback demo, and a short
     `rollout_timeout`.
   - Inputs are validated with a regex before they reach a shell on the server.

## Alternatives considered

| Option | Why not |
|---|---|
| GitHub OIDC + deploy role | the right production choice, but it needs IAM (blocked in the lab) |
| Self-hosted runner on an EC2 with LabInstanceProfile | no secrets in GitHub, but the runner has to exist during every session; LabRole cannot push to ECR (read-only), so the student's credentials would still be needed for push |
| Expose 6443 and run `kubectl` from CI | opens the control plane to the internet (needs a 0.0.0.0/0 rule or GitHub's large IP ranges) |
| Long-lived IAM user access keys | forbidden by the assignment and impossible in the lab |

## Consequences

- CI deploys only while the student has refreshed the secrets. Pushes outside a session still run every gate,
  but skip push and deploy. This is documented and visible in the run.
- The lab credentials have the student's broad lab rights, far more than a deploy role would. The least-privilege
  deploy policy for a real account is in `docs/iam/` (REPORT §8).
- The k3s API stays private, and SSM needs no inbound port. Every deploy is in SSM Run Command history.
- Manifests in S3 are written by both Terraform (at apply) and CI (at deploy). Both come from the same git tree,
  so the next `terraform apply` writes back the same content.
