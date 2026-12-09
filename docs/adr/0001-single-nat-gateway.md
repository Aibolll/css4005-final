# ADR-001: One NAT Gateway for both availability zones

- Status: accepted
- Date: 2026-12-09
- Project: ci-aibol-amantai-2384

## Context

The app tier (k3s nodes) and the db tier (PostgreSQL) live in private subnets in
us-east-1a and us-east-1b. They need outbound internet access for OS packages,
the k3s installer, ECR, Secrets Manager, SSM Session Manager and CloudWatch.
A NAT Gateway costs about $0.045/hour plus $0.005/hour for its public IPv4
address, plus $0.045 per GB processed. The variant budget is **$15/month**, and the
whole platform costs about $0.20/hour.

## Decision

Create **one** NAT Gateway in `public-a` (us-east-1a). The private route tables of
both zones (`rt-private-a`, `rt-private-b`) send `0.0.0.0/0` to it.
Also create a free **S3 Gateway endpoint**, so traffic to S3 (backups, attachments and ECR
image layers) does not go through the NAT.

The choice is one variable: `single_nat_gateway = true` in `terraform.tfvars`.
Setting it to `false` creates one NAT per zone with no other code change.

## Alternatives considered

| Option | Cost per hour | Availability |
|---|---|---|
| One NAT per AZ (2 NATs) | ~$0.10 | Each zone keeps egress if the other zone fails |
| **One NAT (chosen)** | ~$0.05 | If us-east-1a fails, the private subnets in 1b lose **egress** |
| NAT instance (t3.nano) | ~$0.005 | We would have to patch it, and it is a single point of failure |
| No NAT, only VPC interface endpoints | 4-5 endpoints x 2 AZ x $0.01 = ~$0.09 | No access to package mirrors or get.k3s.io |

## Consequences

- We save about $0.05/hour, which is about 25 % of the platform's hourly cost.
- A failure of us-east-1a cuts **outbound** access from us-east-1b. Inbound traffic
  (ALB -> nodes in 1b -> DB replica in 1b) keeps working: running pods already
  have their images, and replication and app-to-DB traffic stay inside the VPC.
  We cannot do the following until the NAT is back, or until we switch to 2 NATs:
  pull new images, install packages, or read Secrets Manager on a fresh boot in 1b.
- The zone-failure drill (REPORT section 13) must state this limitation.
- In production, with real users, we would set `single_nat_gateway = false`.
