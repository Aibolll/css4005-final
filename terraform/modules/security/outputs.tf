# Only ARNs and names are output. They are not secrets.
# The generated passwords are NEVER output: consumers read them from
# Secrets Manager at boot or deploy time.

output "kms_key_arn" {
  description = "ARN of the platform KMS key (secrets, S3, EBS)."
  value       = aws_kms_key.main.arn
  # Consumers (launch templates, ASG) must wait for the key policy that lets the
  # Auto Scaling service-linked role use the key, else agent launches fail.
  depends_on = [aws_kms_key_policy.main]
}

output "kms_alias" {
  description = "Alias of the platform KMS key."
  value       = aws_kms_alias.main.name
}

output "db_secret_arns" {
  description = "DB user -> Secrets Manager ARN (admin, app_rw, app_ro, replicator)."
  value       = { for k, s in aws_secretsmanager_secret.db : k => s.arn }
}

output "secret_names" {
  description = "All secret names, for boot scripts and the deploy job."
  value = merge(
    { for k, s in aws_secretsmanager_secret.db : "db_${k}" => s.name },
    {
      app_secret_key = aws_secretsmanager_secret.app_secret_key.name
      k3s_token      = aws_secretsmanager_secret.k3s_token.name
    }
  )
}

output "app_secret_key_arn" {
  description = "ARN of the app SECRET_KEY secret."
  value       = aws_secretsmanager_secret.app_secret_key.arn
}

output "k3s_token_secret_arn" {
  description = "ARN of the k3s join token secret."
  value       = aws_secretsmanager_secret.k3s_token.arn
}

output "instance_profile_name" {
  description = "Instance profile for every EC2 / launch template (Learner Lab)."
  value       = var.lab_instance_profile_name
}

output "lab_role_arn" {
  description = "ARN of LabRole (the role behind LabInstanceProfile)."
  value       = local.lab_role_arn
}
