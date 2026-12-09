# One private S3 bucket for the platform, named with the variant prefix:
#   items/    app attachments   (written by the app: items/<id>/<uuid>)
#   backups/  PostgreSQL logical backups (pg_dump every 15 min, step 3)
#
# Requirements covered: versioning, lifecycle (old versions expire after
# 14 days, objects move to a cheaper class, backups keep 14 days), Block Public
# Access (all 4 flags), encryption at rest with our KMS key, and a TLS-only bucket
# policy. Downloads use short-lived presigned URLs (app change in a later step).

# LEARNER LAB WORKAROUND: the bucket itself is created by scripts/lab_bucket.py,
# not by aws_s3_bucket. The lab's service control policy denies
# s3:GetBucketObjectLockConfiguration, which aws_s3_bucket reads on every plan,
# so that resource can never be refreshed here. Every bucket SETTING below is
# still a normal Terraform resource. In a real account: aws_s3_bucket + force_destroy.
data "aws_region" "current" {}
data "aws_default_tags" "current" {}

locals {
  bucket_name = "${var.name_prefix}-files"
  bucket_arn  = "arn:aws:s3:::${local.bucket_name}"
}

resource "terraform_data" "bucket" {
  input = {
    name   = local.bucket_name
    region = data.aws_region.current.region
    force  = tostring(var.force_destroy)
    tags   = jsonencode(merge(data.aws_default_tags.current.tags, { Name = local.bucket_name }))
  }

  provisioner "local-exec" {
    command     = "python ${path.module}/scripts/lab_bucket.py create ${self.input.name} ${self.input.region} '${self.input.tags}'"
    interpreter = ["bash", "-c"]
  }

  provisioner "local-exec" {
    when        = destroy
    command     = "python ${path.module}/scripts/lab_bucket.py delete ${self.input.name} ${self.input.region} ${self.input.force}"
    interpreter = ["bash", "-c"]
  }
}

# ACLs off: only the bucket policy and IAM control access.
resource "aws_s3_bucket_ownership_controls" "files" {
  bucket = terraform_data.bucket.output.name

  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

# Block Public Access: no public ACLs, no public bucket policy, ever.
resource "aws_s3_bucket_public_access_block" "files" {
  bucket = terraform_data.bucket.output.name

  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

# Versioning: an overwritten or deleted object keeps its old version, so a
# bad upload or an accidental delete can be undone (until lifecycle expires it).
resource "aws_s3_bucket_versioning" "files" {
  bucket = terraform_data.bucket.output.name

  versioning_configuration {
    status = "Enabled"
  }
}

# Encryption at rest with our customer-managed KMS key. With the bucket key, S3 makes
# far fewer KMS calls, so KMS request cost stays near zero.
resource "aws_s3_bucket_server_side_encryption_configuration" "files" {
  bucket = terraform_data.bucket.output.name

  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.kms_key_arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_lifecycle_configuration" "files" {
  bucket = terraform_data.bucket.output.name

  # Rule 1, whole bucket: old (noncurrent) versions are deleted after
  # 14 days, and unfinished multipart uploads are cleaned up after 7 days.
  rule {
    id     = "expire-noncurrent-versions"
    status = "Enabled"

    filter {}

    noncurrent_version_expiration {
      noncurrent_days = var.backup_retention_days
    }

    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }

  # Rule 2, attachments: after 30 days move to STANDARD_IA (~45 % cheaper
  # per GB, for files that are rarely downloaded).
  rule {
    id     = "attachments-to-standard-ia"
    status = "Enabled"

    filter {
      prefix = "items/"
    }

    transition {
      days          = var.ia_transition_days
      storage_class = "STANDARD_IA"
    }
  }

  # Rule 3, logical DB backups: keep backup_retention_days (14), then delete.
  # Together with rule 1 the deleted backup's version is gone 14 days later.
  rule {
    id     = "backups-retention"
    status = "Enabled"

    filter {
      prefix = "backups/"
    }

    expiration {
      days = var.backup_retention_days
    }
  }

  depends_on = [aws_s3_bucket_versioning.files]
}

# Bucket policy: refuse any request that is not over HTTPS.
data "aws_iam_policy_document" "files" {
  statement {
    sid     = "DenyInsecureTransport"
    effect  = "Deny"
    actions = ["s3:*"]
    resources = [
      local.bucket_arn,
      "${local.bucket_arn}/*",
    ]

    principals {
      type        = "*"
      identifiers = ["*"]
    }

    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "files" {
  bucket = terraform_data.bucket.output.name
  policy = data.aws_iam_policy_document.files.json

  # The public access block must exist first, or AWS may reject the policy call.
  depends_on = [aws_s3_bucket_public_access_block.files]
}
