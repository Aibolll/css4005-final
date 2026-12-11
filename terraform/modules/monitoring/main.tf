# Step 6: monitoring for ci-aibol-amantai-2384 (ADR-008).
#   main.tf      - KMS key for alarms/logs, SNS topic (+ optional e-mail)
#   alarms.tf    - CPU > 70 %, 5xx > 10/min, unhealthy targets, p95, replication lag, disk, pods
#   dashboard.tf - one dashboard: ALB, app RED, nodes/ASG, pods/HPA, DB
#   logs.tf      - log groups (14 days) for fluent-bit + saved Logs Insights queries
#   budget.tf    - $15 budget alert (optional: the lab may deny AWS Budgets)

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  region     = data.aws_region.current.region
  account_id = data.aws_caller_identity.current.account_id
}

# Separate small CMK: CloudWatch alarms can publish to an encrypted SNS topic only
# if the key policy lets cloudwatch.amazonaws.com use the key, and CloudWatch Logs
# needs the same for log-group encryption. The platform key (security module)
# keeps the AWS default policy, which we do not want to widen.
data "aws_iam_policy_document" "observability_key" {
  statement {
    sid       = "AccountAdmin"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.account_id}:root"]
    }
  }

  statement {
    sid       = "CloudWatchAlarmsToSns"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey*"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["cloudwatch.amazonaws.com"]
    }
  }

  statement {
    sid       = "CloudWatchLogs"
    actions   = ["kms:Encrypt", "kms:Decrypt", "kms:ReEncrypt*", "kms:GenerateDataKey*", "kms:Describe*"]
    resources = ["*"]
    principals {
      type        = "Service"
      identifiers = ["logs.${local.region}.amazonaws.com"]
    }
    condition {
      test     = "ArnLike"
      variable = "kms:EncryptionContext:aws:logs:arn"
      values   = ["arn:aws:logs:${local.region}:${local.account_id}:log-group:/${var.name_prefix}/*"]
    }
  }
}

resource "aws_kms_key" "observability" {
  description             = "${var.name_prefix}: SNS alarm topic + CloudWatch log groups"
  enable_key_rotation     = true
  deletion_window_in_days = 7
  policy                  = data.aws_iam_policy_document.observability_key.json

  tags = {
    Name = "${var.name_prefix}-kms-observability"
  }
}

resource "aws_kms_alias" "observability" {
  name          = "alias/${var.name_prefix}-observability"
  target_key_id = aws_kms_key.observability.key_id
}

resource "aws_sns_topic" "alarms" {
  name              = "${var.name_prefix}-alarms"
  kms_master_key_id = aws_kms_key.observability.arn

  tags = {
    Name = "${var.name_prefix}-alarms"
  }
}

# E-mail is personal data, not a secret: it is NOT in terraform.tfvars (public
# repo). Pass it per session: export TF_VAR_alert_email=you@example.com
# AWS sends a confirmation mail; the subscription works only after "Confirm".
resource "aws_sns_topic_subscription" "email" {
  count     = var.alert_email == "" ? 0 : 1
  topic_arn = aws_sns_topic.alarms.arn
  protocol  = "email"
  endpoint  = var.alert_email
}
