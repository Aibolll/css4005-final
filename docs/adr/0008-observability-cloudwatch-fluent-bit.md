# ADR-008: Observability: CloudWatch metrics, alarms and dashboard; fluent-bit for logs; custom metrics from timers

- Status: accepted
- Date: 2026-12-11
- Project: ci-aibol-amantai-2384

## Context

Required:
- dashboards for the LB, app RED, nodes/pods/HPA and the DB;
- ≥ 4 alarms, including CPU > 70 % and 5xx > 10/min;
- centralized logs and a saved query by `request_id`.

Constraints:
- $15 budget;
- the platform is destroyed after each session;
- no IAM roles of our own;
- 2 GB RAM t3.small nodes.

## Decision

- **CloudWatch only**, all in Terraform (`modules/monitoring`).
  - ALB metrics give RED for free: RequestCount, 5xx, TargetResponseTime p50/p95/p99.
  - EC2/ASG metrics give node CPU and instance counts.
- **Custom metrics without an agent**: small systemd timers call `aws cloudwatch put-metric-data` every minute
  (namespace `CampusPlatform`, dimension `Project`).
  - DB nodes: `ReplicationLagSeconds`, `ReplicasStreaming`, `DataDiskUsedPercent`.
  - k3s server: `NodesReady`, `AppPodsReady`, `AppPodRestarts`, `HpaCurrent/DesiredReplicas`,
    `HpaCpuUtilization`. The same job deletes Node objects of agents the ASG has terminated.
- **Alarms** → one SNS topic (encrypted with its own CMK; an e-mail subscription is optional and passed per
  session):

  | Alarm | Condition |
  |---|---|
  | CPU | > 70 % for 2 × 5 min, on the agent ASG, the k3s server and both DB nodes |
  | 5xx | target + ALB 5xx > 10 per minute |
  | Unhealthy targets | > 0 for 2 min |
  | Latency | p95 > 1 s for 3 min |
  | Replication lag | > 60 s for 3 min; **missing data = breaching** |
  | DB disk | > 80 % |
  | App pods | ready < 2 for 3 min; missing data = breaching |

- **Logs**: a fluent-bit DaemonSet ships all container logs to CloudWatch Logs.
  - It runs in namespace `logging`, the only `privileged` one, because it needs hostPath `/var/log`.
  - Log groups (14 days, KMS): `/<prefix>/app` for the app pods, `/<prefix>/cluster` for everything else,
    including Traefik access logs.
  - `Merge_Log` turns the app's JSON lines into fields.
  - Saved Logs Insights queries: follow one `request_id`, 5xx/errors, latency by path.
- **Budget**: `aws_budgets_budget` at $15 behind `enable_budget` (default off). The lab may deny AWS Budgets;
  in that case we document it and track spend in `COST_LOG.md` + the lab counter.

## Alternatives considered

| Option | Why not |
|---|---|
| Prometheus + Grafana in k3s | ~0.5-1 GB RAM on 2 GB nodes, a PV for data, and everything lost on every destroy; better UX, wrong size for this lab |
| CloudWatch agent / Container Insights | heavier agent per node; Container Insights custom metrics cost per metric × pods; our 6 cluster metrics cover the requirements |
| Amazon Managed Prometheus/Grafana | needs IAM roles/workspaces we cannot create in the lab; cost |
| Logs only on the nodes (`kubectl logs`) | not centralized; lost when the ASG replaces a node |

## Consequences

- Custom metric cost: ~12 metrics × $0.30/month, prorated by hours up, i.e. cents per session. Dashboard: free
  up to 3. Alarms: ~11 × $0.10/month prorated. Logs: small volume.
- Pod-level CPU per pod is not on the dashboard: the HPA's aggregate (`HpaCpuUtilization`) is.
  `kubectl top pods` is used during the load test.
- If the k3s server is down, both the pods alarm and the lag alarm (when the DB is down) fire through
  missing data. This is intended: silence is treated as failure.
- fluent-bit runs as root (read-only, no capabilities) and uses hostPath. These are Trivy LOW/MEDIUM findings,
  accepted in REPORT §10. The image tag is pinned (`3.2.10`), not a digest.
- Postgres logs stay in journald on the DB VMs (not shipped). This is a known gap: the next step would be a
  fluent-bit systemd service on the DB nodes.
