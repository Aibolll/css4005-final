# Identity in AWS Academy Learner Lab.
#
# The lab FORBIDS creating IAM users, roles and policies, so this module has no
# aws_iam_role / aws_iam_policy / aws_iam_instance_profile resources. Every EC2
# instance and launch template uses the existing instance profile
# "LabInstanceProfile" (role "LabRole"). We pass its NAME to the other modules.
#
# We do not use a data "aws_iam_role" lookup on purpose: it needs iam:GetRole,
# which may be denied in the lab and would break `plan`. The ARN is built from
# the account ID, which sts:GetCallerIdentity always returns.
#
# The least-privilege policies we WOULD attach in a real account are in
# docs/iam/*.json and explained in REPORT.md section 8.

data "aws_caller_identity" "current" {}
data "aws_partition" "current" {}

locals {
  lab_role_arn = "arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:role/${var.lab_role_name}"
}
