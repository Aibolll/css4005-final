variable "name_prefix" {
  description = "Prefix for every resource name (variant resource_prefix)."
  type        = string
}

variable "availability_zones" {
  description = "Two AZs: primary in [0], replica in [1]."
  type        = list(string)
}

variable "db_subnet_ids" {
  description = "DB subnets ordered by AZ (from the network module)."
  type        = list(string)
}

variable "db_subnet_cidrs" {
  description = "DB subnet CIDRs ordered by AZ (fixed node IPs, pg_hba replication lines)."
  type        = list(string)
}

variable "app_subnet_cidrs" {
  description = "App subnet CIDRs (pg_hba: app_rw/app_ro may connect only from here)."
  type        = list(string)
}

variable "db_security_group_id" {
  description = "Security group of the DB tier (5432 from the app SG only)."
  type        = string
}

variable "instance_type" {
  description = "EC2 type of the DB nodes."
  type        = string
}

variable "instance_profile_name" {
  description = "Instance profile (Learner Lab: LabInstanceProfile)."
  type        = string
}

variable "kms_key_arn" {
  description = "KMS key for the root and data EBS volumes."
  type        = string
}

variable "bucket_name" {
  description = "S3 bucket: scripts/db/ (boot scripts) and backups/ (pg_dump)."
  type        = string
}

variable "secret_names" {
  description = "Secret names from the security module (keys db_admin, db_app_rw, db_app_ro, db_replicator)."
  type        = map(string)
}

variable "postgres_version" {
  description = "PostgreSQL major version from the PGDG apt repository."
  type        = number
  default     = 17
}

variable "db_name" {
  description = "Application database name."
  type        = string
  default     = "campus"
}

variable "password_min_length" {
  description = "Variant password policy: min length (credcheck)."
  type        = number
}

variable "password_require_symbol" {
  description = "Variant password policy: symbol required (credcheck min_special 1 or 0)."
  type        = bool
}

variable "backup_interval_minutes" {
  description = "pg_dump + EBS snapshot interval = variant RPO (15)."
  type        = number

  validation {
    condition     = contains([5, 10, 15, 20, 30, 60], var.backup_interval_minutes)
    error_message = "backup_interval_minutes must divide 60 (systemd OnCalendar *:0/N)."
  }
}

variable "rto_minutes" {
  description = "Variant RTO, used by restore-test.sh for PASS/FAIL."
  type        = number
}

variable "backup_retention_days" {
  description = "Variant retention for EBS snapshots (S3 lifecycle handles pg_dump files)."
  type        = number
}

variable "data_volume_size_gb" {
  description = "Size of the separate data disk of each node (lab max 100)."
  type        = number
}

variable "root_volume_size_gb" {
  description = "Root (OS) disk size."
  type        = number
  default     = 10
}

variable "host_number" {
  description = "Host number of the DB nodes inside their /24 (fixed private IPs: .10)."
  type        = number
  default     = 10
}

variable "egress_ready" {
  description = "module.network.egress_ready: nodes are created only after NAT + private routes exist."
  type        = string
}
