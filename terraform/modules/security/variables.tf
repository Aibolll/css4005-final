variable "name_prefix" {
  description = "Prefix for every resource name (variant resource_prefix)."
  type        = string
}

variable "password_min_length" {
  description = "Variant password policy: minimum length (13)."
  type        = number
}

variable "password_require_symbol" {
  description = "Variant password policy: symbol required? (false). Generated passwords use no symbols when false: no quoting problems in DB URLs and shells."
  type        = bool
}

variable "db_password_length" {
  description = "Length of generated DB passwords. Must be >= password_min_length."
  type        = number
  default     = 24

  validation {
    condition     = var.db_password_length >= var.password_min_length
    error_message = "db_password_length must be >= the variant password_min_length."
  }
}

variable "secret_key_length" {
  description = "Length of the app SECRET_KEY (the app refuses to start below 32)."
  type        = number
  default     = 48

  validation {
    condition     = var.secret_key_length >= 32
    error_message = "SECRET_KEY must be at least 32 characters."
  }
}

variable "secret_recovery_window_days" {
  description = "Secrets Manager recovery window. 0 = delete at once, so destroy/apply every lab session does not fail on 'secret scheduled for deletion'."
  type        = number
  default     = 0
}

variable "kms_deletion_window_days" {
  description = "KMS key deletion window (AWS minimum is 7 days)."
  type        = number
  default     = 7
}

variable "lab_role_name" {
  description = "Existing IAM role of the Learner Lab. We cannot create roles."
  type        = string
  default     = "LabRole"
}

variable "lab_instance_profile_name" {
  description = "Existing instance profile of the Learner Lab, attached to every EC2 / launch template."
  type        = string
  default     = "LabInstanceProfile"
}
