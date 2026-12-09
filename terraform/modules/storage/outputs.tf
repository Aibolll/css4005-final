output "bucket_name" {
  description = "Bucket name (app env BUCKET)."
  value       = terraform_data.bucket.output.name
}

output "bucket_arn" {
  description = "Bucket ARN."
  value       = local.bucket_arn
}

output "attachments_prefix" {
  description = "Key prefix of app attachments."
  value       = "items/"
}

output "backups_prefix" {
  description = "Key prefix of PostgreSQL logical backups."
  value       = "backups/"
}
