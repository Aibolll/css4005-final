# Private registry for the app image. CI pushes with the lab credentials (the
# console user may push); nodes pull with LabRole (read-only on ECR).

resource "aws_ecr_repository" "app" {
  name = "${var.name_prefix}-app"

  # A tag (= git SHA) can never be overwritten: what was scanned and deployed
  # is exactly what runs. Rollback = deploy an older SHA.
  image_tag_mutability = "IMMUTABLE"

  image_scanning_configuration {
    scan_on_push = true # basic scan (CVE list) on every push
  }

  encryption_configuration {
    encryption_type = "KMS"
    kms_key         = var.kms_key_arn
  }

  # Lab: destroy every session; the repository may still contain images.
  force_delete = true

  tags = {
    Name = "${var.name_prefix}-app"
  }
}

# Keep storage (and cost) small: only the 10 newest images survive.
resource "aws_ecr_lifecycle_policy" "app" {
  repository = aws_ecr_repository.app.name

  policy = jsonencode({
    rules = [{
      rulePriority = 1
      description  = "keep the 10 newest images"
      selection = {
        tagStatus   = "any"
        countType   = "imageCountMoreThan"
        countNumber = 10
      }
      action = { type = "expire" }
    }]
  })
}
