# Load test (step 5): ci-aibol-amantai-2384

Tool: [k6](https://k6.io), run in Docker from the laptop against the ALB. Profile = variant `steady`:
2 min ramp-up → flat plateau (default 10 min, 40 virtual users) → 2 min ramp-down.
Thresholds: errors < 1 %, p95 < `P95_MS` (default **1200 ms**: the test runs from a laptop in Kazakhstan to
us-east-1, so the network alone adds several hundred ms; override with `P95_MS=800 bash loadtest/run-loadtest.sh …`).

**If the p95 threshold is not met, first look at the network latency, not at the platform:**
`curl -sk -o /dev/null -w "%{time_total}\n" https://<alb-dns>/healthz` (repeat ~10 times). If that alone is
~0.3-0.5 s, the gap is the distance to us-east-1. Compare with the ALB's own `TargetResponseTime` p95 on the
dashboard, which is server-side only.

```bash
bash loadtest/run-loadtest.sh "$(terraform -chdir=terraform output -raw alb_url)" 40 10m
```

While it runs, record these in **separate terminals**; these are the graphs for REPORT §5:

| What | Command / place | Evidence file |
|---|---|---|
| Pods + HPA (on the k3s server, SSM) | `kubectl -n campus get hpa campus-app -w` and `watch -n5 kubectl -n campus get pods -o wide` | `load-02-hpa-watch.txt` (+ screen clip) |
| Pod CPU | `kubectl top pods -n campus` every ~30 s | `load-03-top.txt` |
| Nodes | `watch -n15 kubectl get nodes -L topology.kubernetes.io/zone` + EC2 → Auto Scaling Groups → Activity | `load-04-nodes.txt`, `load-04-asg-activity.png` |
| Requests, 5xx, latency p95 | CloudWatch dashboard `ci-aibol-amantai-2384` (step 6), time range = the test | `load-05-dashboard.png` |
| Load generator view | k6 summary (saved automatically) | `load-01-k6-*.txt/json` |

If the HPA does not move, raise the load: `run-loadtest.sh <url> 80 10m`. All three endpoints are light
(`/api/admin/check-password` answers in ~1 ms locally), so CPU comes mainly from request volume (uvicorn + JSON
+ DB round trips). Keep the plateau ≤ 15 min (cost).
After the test: the HPA scales back to 2 pods after the 5-minute stabilization window. The ASG
scales in after its cooldown; capture both on the dashboard.
