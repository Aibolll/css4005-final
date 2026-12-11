# ADR-005: k3s on EC2 (one server + agent ASG), ingress through Traefik NodePort, deploy through SSM

- Status: accepted
- Date: 2026-12-11
- Project: ci-aibol-amantai-2384 (variant `cluster = k3s-on-autoscaled-vms`)

## Context

The variant requires Kubernetes on our own VMs:
- k3s;
- worker nodes in an Auto Scaling Group with min ≥ 2, spread over 2 zones;
- the join token taken from a secret store.

Learner Lab limits:
- at most 9 running instances, types nano…large;
- no IAM roles of our own: every node gets `LabInstanceProfile`;
- the lab stops instances between sessions;
- the variant budget is $15.

The DB already uses 2 instances.

## Decision

1. **Control plane: one k3s server** on its own EC2 (`t3.small`, app subnet in zone a), with a **fixed private
   IP 10.204.10.10**.
   - Agents always find `https://10.204.10.10:6443`, even after a lab stop/start.
   - The server is tainted `CriticalAddonsOnly=true:NoSchedule`, so app pods run only on agents. The k3s
     add-ons that tolerate the taint may stay on the server.
2. **Agents in an ASG**: `min 2 / desired 2 / max 4` over app-a and app-b (both zones), EC2 health checks.
   - Each node labels itself `topology.kubernetes.io/zone=<AZ>` from IMDS. The Deployment's
     `topologySpreadConstraints` use this label.
   - A root-module `check` keeps server + agents + DB (+ probes) ≤ 9.
3. **Join token**: `random_password` → Secrets Manager. At boot it is read with the instance profile into
   `/etc/campus-k3s/token` (0400) and passed as `--token-file`. User data contains only the secret *name*.
4. **Versions**: the server installs from the `stable` channel and publishes its exact version to
   `s3://…/state/k3s-version`. Agents (possibly launched days later by the ASG) install exactly that version:
   an agent must never be newer than the server.
5. **Ingress path**: ALB (step 5) → NodePort 30080 on every node → bundled Traefik (configured as NodePort by a
   `HelmChartConfig`) → Ingress → Service → pods. ServiceLB (klipper) is disabled.
6. **Registry**: ECR with immutable tags (= git SHA), scan on push and KMS.
   - Nodes pull with an `imagePullSecret` that a systemd timer refreshes every 6 h, because an ECR token
     lives 12 h. LabRole is read-only on ECR.
   - CI pushes with the lab credentials.
7. **Deploy**: the k8s API is **not exposed**. CI (or the student) runs `deploy.sh` on the server through **SSM
   Run Command**. `deploy.sh`:
   - creates the app Secret from Secrets Manager **at deploy time**;
   - renders the manifests;
   - applies them and waits for `rollout status`;
   - on failure, runs `rollout undo` automatically.

## Alternatives considered

| Option | Why not |
|---|---|
| EKS | not the variant; control plane $0.10/h ≈ $73/month; needs its own IAM roles (not allowed in the lab) |
| 3 k3s servers with embedded etcd (HA control plane) | +2 always-on t3.small (~+$0.04/h, about +40 % compute cost); 3 servers + 4 agents + 2 DB = 9, exactly the lab limit, leaving no room for probes or a surge instance |
| Server inside an ASG of 1 | a replacement server starts with an empty datastore unless we add external etcd/DB; more moving parts for little gain in a lab |
| Public k8s API (6443 on the ALB/NLB) for `kubectl` from CI | opens the control plane to the internet; SSM needs no inbound port |
| k3s `registries.yaml` with static ECR credentials | the ECR token expires after 12 h, and static keys on nodes are forbidden |

## Consequences

- **The control plane is a single point of failure.** If the server dies, running pods keep serving traffic,
  but nothing can be scheduled or scaled until it returns or is rebuilt with `terraform apply -replace`; CI then
  redeploys. This is accepted for the lab and is shown in the zone-failure drill (step 7).
- **Hop limit 2 on IMDSv2**: pods can reach the node's instance role. The app uses it for S3 (no keys in pods),
  but every pod gets LabRole's broad rights. In a real account each node role would be least-privilege
  (docs/iam/k3s-node-policy.json), or IRSA-style per-pod roles would be used.
- **Scale-in does not drain nodes** (a lifecycle hook needs its own IAM role). PDB `minAvailable: 1` and
  2+ replicas spread over zones limit the impact; pods are rescheduled within seconds.
- **Boot needs internet egress**, both for apt and for the k3s installer from get.k3s.io / GitHub.
  - Nodes depend on `module.network.egress_ready` (NAT + routes) in Terraform.
  - The boot scripts wait for egress, retry each download, and fail with a clear `FATAL` message.
- **The installer is fetched from get.k3s.io at boot**: a supply-chain trust in the k3s project. The version
  is recorded in S3 for every cluster build.
