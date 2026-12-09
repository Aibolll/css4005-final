# One customer-managed KMS key (CMK) for the whole platform:
# Secrets Manager secrets, the S3 bucket and (next steps) EBS volumes.
# Cost: $1/month, billed per hour (~$0.0014/h), so it is fine to create and
# destroy it every session.
#
# Key policy: we use the AWS default policy (not set explicitly). It gives the account
# root full control and delegates access to IAM policies. In the lab this means
# LabRole (instances) and voclabs (Terraform) can use the key through their IAM
# permissions. In a real account the key policy would name only the app/DB roles
# (see docs/iam/).

resource "aws_kms_key" "main" {
  description             = "${var.name_prefix}: secrets, S3 bucket and EBS encryption"
  enable_key_rotation     = true # AWS rotates the key material every year
  deletion_window_in_days = var.kms_deletion_window_days

  tags = {
    Name = "${var.name_prefix}-kms"
  }
}

resource "aws_kms_alias" "main" {
  name          = "alias/${var.name_prefix}"
  target_key_id = aws_kms_key.main.key_id
}
