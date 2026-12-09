# ADR-004: Create the S3 bucket with a script (terraform_data), not aws_s3_bucket: Learner Lab SCP

- Status: accepted (Learner Lab only)
- Date: 2026-12-09
- Project: ci-aibol-amantai-2384

## Context

The first `terraform apply` of the storage module created the bucket and then failed:

```
reading S3 Bucket (ci-aibol-amantai-2384-files) object lock configuration:
GetObjectLockConfiguration ... AccessDenied ... not authorized to perform:
s3:GetBucketObjectLockConfiguration ... with an explicit deny in a service control policy
(arn:aws:organizations::680226013329:policy/o-wu13aa9u62/service_control_policy/p-md4h7ar4)
```

The Learner Lab organization's **service control policy (SCP)** denies `s3:GetBucketObjectLockConfiguration`.
We cannot change an SCP: it is above our account. The AWS provider (v6.75) reads the Object Lock configuration
in the **read** step of `aws_s3_bucket`, which runs after create and on every plan/refresh. So a bucket managed
by `aws_s3_bucket` can be created, but it can never be refreshed, planned or destroyed in this lab.
Evidence: `evidence/s2-01-apply.txt`.

## Decision

- The bucket **itself** is created and deleted by
  [`modules/storage/scripts/lab_bucket.py`](../../terraform/modules/storage/scripts/lab_bucket.py) (AWS CLI),
  called from a `terraform_data` resource with a create and a destroy `local-exec` provisioner.
  - Create is idempotent: an existing bucket is kept.
  - It also applies the `Project` and other default tags.
  - Delete with `force_destroy = true` removes every object version and delete marker, then the bucket.
- **Every setting of the bucket stays a normal Terraform resource** and works as before:
  - `aws_s3_bucket_versioning`;
  - `aws_s3_bucket_server_side_encryption_configuration` (SSE-KMS with our CMK + bucket key);
  - `aws_s3_bucket_public_access_block` (all 4 flags);
  - `aws_s3_bucket_ownership_controls` (ACLs off);
  - `aws_s3_bucket_lifecycle_configuration` (3 rules);
  - `aws_s3_bucket_policy` (HTTPS only).

  None of them calls `GetBucketObjectLockConfiguration`. They were applied successfully and verified via the
  API (`evidence/st-01-bucket-settings.txt`, `st-02-lifecycle.json`).

## Alternatives considered

| Option | Why not |
|---|---|
| Plain `aws_s3_bucket` | read fails on the SCP deny: no plan, refresh or destroy is possible |
| Pin an older AWS provider | the bucket resource reads Object Lock in the versions we would realistically use (v4 split the bucket into separate resources and kept this read). Going back to v3 would also lose `aws_vpc_security_group_*_rule` (v5+) and other features we use, and v3 is unmaintained. Not tested further: the cost outweighs the benefit |
| `lifecycle { ignore_changes }` on `aws_s3_bucket` | ignore_changes does not skip the read API call |
| `terraform state rm` after every apply | manual, and destroy would leave the bucket behind |
| `awscc_s3_bucket` (Cloud Control) | the Cloud Control read handler for AWS::S3::Bucket also reads the bucket configuration with the caller's credentials. It probably hits the same SCP; not worth a second provider |
| Ask for an SCP change | impossible in Learner Lab |

## Consequences

- **IaC scanners (Checkov / tfsec / Trivy config)**: their S3 checks (versioning, encryption, public access,
  logging…) are keyed on an `aws_s3_bucket` resource. Without one, most bucket checks **do not run** (a false
  "pass", not a real pass), and some checks that link settings to a bucket may report "not found". The security
  findings table states this, and the settings are proven by the API evidence instead of the scanner.
- **Destroy**: needs `python`, `bash` and the AWS CLI on the machine that runs `terraform destroy` (already
  required to run this project). The destroy provisioner deletes **all** versions, including pg_dump backups:
  intended in the lab. If the lab credentials expire mid-destroy, the bucket stays. Re-run destroy, or run
  `python terraform/modules/storage/scripts/lab_bucket.py delete ci-aibol-amantai-2384-files us-east-1 true`.
- **Drift**: `terraform_data` does not refresh the bucket. If someone deletes it by hand, the setting resources
  fail on the next plan, which makes the problem visible.
- **Real account**: replace `terraform_data.bucket` with `aws_s3_bucket` + `force_destroy` (or `false` in
  production). All setting resources stay unchanged.
