# One customer-managed KMS key (CMK) for the whole platform:
# Secrets Manager secrets, the S3 bucket and (next steps) EBS volumes.
# Cost: $1/month, billed per hour (~$0.0014/h), so it is fine to create and
# destroy it every session.
#
# Key policy (aws_kms_key_policy below): statement 1 is the AWS default (account
# root full control, access delegated to IAM policies), so LabRole (instances)
# and voclabs (Terraform) keep using the key through their IAM permissions.
# Statements 2-3 name the EC2 Auto Scaling service-linked role: it launches the
# k3s agents with CMK-encrypted EBS volumes, and a service-linked role cannot be
# given key access through IAM. Without them every agent launch fails with
# Client.InvalidKMSKey.InvalidState (seen live 2026-12-12). In a real account the
# key policy would name only the app/DB roles (see docs/iam/).

resource "aws_kms_key" "main" {
  description             = "${var.name_prefix}: secrets, S3 bucket and EBS encryption"
  enable_key_rotation     = true # AWS rotates the key material every year
  deletion_window_in_days = var.kms_deletion_window_days

  tags = {
    Name = "${var.name_prefix}-kms"
  }
}

locals {
  account_root_arn = "arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:root"
  asg_service_role_arn = join("", [
    "arn:${data.aws_partition.current.partition}:iam::${data.aws_caller_identity.current.account_id}:",
    "role/aws-service-role/autoscaling.amazonaws.com/AWSServiceRoleForAutoScaling",
  ])
}

# Separate resource (not the key's `policy` argument): changing it updates the
# policy in place (PutKeyPolicy) and never replaces the key.
resource "aws_kms_key_policy" "main" {
  key_id = aws_kms_key.main.id

  policy = jsonencode({
    Version = "2012-10-17"
    Id      = "${var.name_prefix}-kms-policy"
    Statement = [
      {
        Sid       = "EnableRootAndIamPolicies"
        Effect    = "Allow"
        Principal = { AWS = local.account_root_arn }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Sid       = "AllowAutoScalingServiceRoleUseOfKey"
        Effect    = "Allow"
        Principal = { AWS = local.asg_service_role_arn }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey",
        ]
        Resource = "*"
      },
      {
        Sid       = "AllowAutoScalingServiceRoleGrantsForAwsResources"
        Effect    = "Allow"
        Principal = { AWS = local.asg_service_role_arn }
        Action    = "kms:CreateGrant"
        Resource  = "*"
        Condition = {
          Bool = { "kms:GrantIsForAWSResource" = "true" }
        }
      },
    ]
  })
}

resource "aws_kms_alias" "main" {
  name          = "alias/${var.name_prefix}"
  target_key_id = aws_kms_key.main.key_id
}
