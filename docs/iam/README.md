# Least-privilege IAM design (what we WOULD attach in a real account)

Learner Lab forbids creating IAM roles and policies, so every instance uses
`LabInstanceProfile` / `LabRole`. That role is much broader than needed. These files
show the policies we would attach instead, one role per VM role:

| Role (real account) | Attached to | Policy | Extra managed policy |
|---|---|---|---|
| `ci-aibol-amantai-2384-k3s-node` | k3s server + agent ASG | [k3s-node-policy.json](k3s-node-policy.json) | `AmazonSSMManagedInstanceCore` (Session Manager) |
| `ci-aibol-amantai-2384-db-node` | PostgreSQL primary + replica | [db-node-policy.json](db-node-policy.json) | `AmazonSSMManagedInstanceCore` |

`ACCOUNT_ID` and `KMS_KEY_ID` are placeholders (`terraform output` / `aws sts get-caller-identity`).
Secret ARNs end in `-*` because Secrets Manager appends a random 6-character suffix.

What each role can NOT do (for the defense):
- k3s node: cannot read `db/admin`, `db/app_ro`, `db/replicator`, cannot touch `backups/`, cannot push to ECR.
- db node: cannot read the app SECRET_KEY or the k3s token, cannot touch `items/`, cannot pull images.
  It can snapshot only volumes tagged `Project=ci-aibol-amantai-2384, Role=pgdata`, delete only snapshots its own
  script created (`CreatedBy=ebs-snapshot.sh`), and change only the `DbRole` tag of DB instances (failover).
- KMS decrypt works only when the call goes through Secrets Manager or S3 (`kms:ViaService`).
