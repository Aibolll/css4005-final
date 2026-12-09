variable "name_prefix" {
  description = "Prefix for every resource name (variant resource_prefix)."
  type        = string
}

variable "kms_key_arn" {
  description = "KMS key (from the security module) for SSE-KMS bucket encryption."
  type        = string
}

variable "backup_retention_days" {
  description = "Variant backup_retention_days (14): logical backups in backups/ and old (noncurrent) object versions are deleted after this many days."
  type        = number
}

variable "ia_transition_days" {
  description = "Days before current objects move to STANDARD_IA (cheaper storage, AWS minimum 30)."
  type        = number
  default     = 30

  validation {
    condition     = var.ia_transition_days >= 30
    error_message = "S3 requires at least 30 days before a transition to STANDARD_IA."
  }
}

variable "force_destroy" {
  description = "Allow `terraform destroy` to delete a non-empty, versioned bucket. true in the lab (we destroy every session); false in production."
  type        = bool
  default     = true
}
