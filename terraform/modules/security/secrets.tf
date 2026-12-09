# Every credential of the platform is GENERATED here (random_password) and
# STORED in AWS Secrets Manager, encrypted with our KMS key.
#
# Nobody types or sees a password, and none of them is written to git, tfvars,
# user data, the Docker image or Terraform outputs. Instances read them at
# boot with the LabInstanceProfile role (aws secretsmanager get-secret-value)
# and write them to *_FILE paths with mode 0400. Kubernetes Secrets are created
# from them at deploy time.
#
# Known limitation: Terraform state DOES contain the generated values. State is
# local, .gitignored and never leaves the student's laptop (REPORT section 8 + 11).
#
# Secret value = the plain string, so a boot script can do
#   aws secretsmanager get-secret-value --secret-id <name> \
#     --query SecretString --output text > /run/secrets/x && chmod 0400 /run/secrets/x

locals {
  # Secret name -> what it is. Names start with the prefix, e.g.
  # "ci-aibol-amantai-2384/db/app_rw".
  db_users = {
    admin      = "PostgreSQL schema owner (migrations, not used by the app)"
    app_rw     = "PostgreSQL app user: DML on the app schema (DB_PASSWORD of the app)"
    app_ro     = "PostgreSQL read-only user (reports, replica)"
    replicator = "PostgreSQL replication user (primary -> replica streaming)"
  }
}

# --- DB passwords --------------------------------------------------------------
# Policy of the variant: min length 13, symbol NOT required. We generate 24
# characters with at least one upper, lower and digit, and no symbols. That passes the
# policy and avoids quoting problems in connection strings and shells.
resource "random_password" "db" {
  for_each = local.db_users

  length      = var.db_password_length
  special     = var.password_require_symbol
  min_special = var.password_require_symbol ? 1 : 0
  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "aws_secretsmanager_secret" "db" {
  for_each = local.db_users

  name                    = "${var.name_prefix}/db/${each.key}"
  description             = each.value
  kms_key_id              = aws_kms_key.main.arn
  recovery_window_in_days = var.secret_recovery_window_days

  tags = {
    Name = "${var.name_prefix}-secret-db-${each.key}"
    Tier = "db"
  }
}

resource "aws_secretsmanager_secret_version" "db" {
  for_each = local.db_users

  secret_id     = aws_secretsmanager_secret.db[each.key].id
  secret_string = random_password.db[each.key].result
}

# --- App SECRET_KEY ------------------------------------------------------------
# The app refuses to start if SECRET_KEY is shorter than 32 characters.
resource "random_password" "app_secret_key" {
  length      = var.secret_key_length
  special     = false
  min_upper   = 1
  min_lower   = 1
  min_numeric = 1
}

resource "aws_secretsmanager_secret" "app_secret_key" {
  name                    = "${var.name_prefix}/app/secret_key"
  description             = "SECRET_KEY of the app (>= 32 chars)"
  kms_key_id              = aws_kms_key.main.arn
  recovery_window_in_days = var.secret_recovery_window_days

  tags = {
    Name = "${var.name_prefix}-secret-app-secret-key"
    Tier = "app"
  }
}

resource "aws_secretsmanager_secret_version" "app_secret_key" {
  secret_id     = aws_secretsmanager_secret.app_secret_key.id
  secret_string = random_password.app_secret_key.result
}

# --- k3s cluster join token ----------------------------------------------------
# The k3s server starts with --token from this secret; agents in the ASG read
# the same secret at boot to join. It is never hard-coded in user data.
resource "random_password" "k3s_token" {
  length  = 64
  special = false
}

resource "aws_secretsmanager_secret" "k3s_token" {
  name                    = "${var.name_prefix}/k3s/token"
  description             = "k3s cluster join token (server + agents)"
  kms_key_id              = aws_kms_key.main.arn
  recovery_window_in_days = var.secret_recovery_window_days

  tags = {
    Name = "${var.name_prefix}-secret-k3s-token"
    Tier = "app"
  }
}

resource "aws_secretsmanager_secret_version" "k3s_token" {
  secret_id     = aws_secretsmanager_secret.k3s_token.id
  secret_string = random_password.k3s_token.result
}

# Automatic rotation is NOT enabled: it needs a Lambda function with its own
# IAM role, which Learner Lab cannot create. The manual zero-downtime rotation
# plan for app_rw is in REPORT.md section 8.
