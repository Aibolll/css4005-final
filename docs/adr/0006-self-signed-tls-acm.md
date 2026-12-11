# ADR-006: HTTPS on the ALB with a self-signed certificate imported into ACM

- Status: accepted (Learner Lab, no domain)
- Date: 2026-12-11
- Project: ci-aibol-amantai-2384

## Context

The assignment wants HTTPS on the load balancer. A publicly trusted certificate from ACM requires domain
validation (DNS or e-mail) for a domain we control. We have no domain: the only name is the ALB's generated DNS
name `*.elb.amazonaws.com`, which belongs to AWS, so no public CA will issue a certificate for it.

## Decision

- Terraform (`hashicorp/tls`) generates an RSA-2048 key and a self-signed X.509 certificate.
  - CN and SAN = the ALB DNS name.
  - Valid 30 days, renewed by Terraform 3 days before expiry.
  - Usages: `server_auth`, `digital_signature`, `key_encipherment`.
- It is imported into ACM (`aws_acm_certificate` with `private_key` + `certificate_body`) and attached to the
  HTTPS listener.
- Listener security policy `ELBSecurityPolicy-TLS13-1-2-2021-06`: TLS 1.2 and 1.3 only.
- Port 80 answers `301` to HTTPS, so there is no plain-HTTP path to the app.
- TLS ends at the ALB. ALB → NodePort traffic stays inside the VPC: sg-alb → sg-app only, port 30080.

## Alternatives considered

| Option | Why not |
|---|---|
| ACM public certificate | needs a domain we control (DNS or e-mail validation) |
| Let's Encrypt (cert-manager in k3s) | also needs a domain; HTTP-01 for `*.elb.amazonaws.com` is impossible |
| Buy a domain + Route 53 hosted zone | costs money (~$12/year + $0.50/month) and is not needed for the grade; would be the production choice |
| HTTP only | fails the requirement and sends data in clear text |
| TLS passthrough to Traefik with its own cert | same trust problem, and TLS settings + health checks get harder |

## Consequences

- Browsers and `curl` show "certificate not trusted": use `curl -k` or accept the warning. Encryption is real,
  only identity verification is missing. The load test uses `insecureSkipTLSVerify`.
- **The private key is in the Terraform state** (tls_private_key). The state is local and `.gitignore`d, and the
  key is never in git, outputs or logs. In production we would use an ACM-issued certificate, whose private key
  never leaves AWS.
- A new ALB, for example after `destroy`/`apply` in every lab session, has a new DNS name. Terraform then
  issues a new certificate automatically (`create_before_destroy` on the ACM certificate).
- Production path: register a domain → Route 53 → `aws_acm_certificate` with DNS validation → the same
  listener. Only the `certificate_arn` changes.
