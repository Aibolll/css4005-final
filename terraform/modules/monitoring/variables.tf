variable "name_prefix" {
  description = "Prefix for every resource name (variant resource_prefix)."
  type        = string
}

variable "alert_cpu_pct" {
  description = "Variant: CPU alarm threshold, percent."
  type        = number
}

variable "alert_5xx_per_min" {
  description = "Variant: 5xx alarm threshold, responses per minute."
  type        = number
}

variable "hpa_cpu_target" {
  description = "Variant HPA CPU target (dashboard annotation)."
  type        = number
}

variable "node_cpu_target" {
  description = "ASG target-tracking CPU % (dashboard annotation)."
  type        = number
}

variable "monthly_budget_usd" {
  description = "Variant budget cap in USD."
  type        = number
}

variable "log_retention_days" {
  description = "CloudWatch Logs retention (variant backup_retention_days = 14)."
  type        = number
}

variable "alb_arn_suffix" {
  description = "ALB ARN suffix (CloudWatch dimension LoadBalancer)."
  type        = string
}

variable "target_group_arn_suffix" {
  description = "Target group ARN suffix (CloudWatch dimension TargetGroup)."
  type        = string
}

variable "agent_asg_name" {
  description = "k3s agent Auto Scaling Group name."
  type        = string
}

variable "k3s_server_id" {
  description = "k3s server instance ID."
  type        = string
}

variable "db_instance_ids" {
  description = "role (primary/replica) -> DB instance ID."
  type        = map(string)
}

variable "p95_latency_seconds" {
  description = "p95 TargetResponseTime alarm threshold, seconds (server side)."
  type        = number
  default     = 1
}

variable "replication_lag_seconds" {
  description = "Replication lag alarm threshold, seconds."
  type        = number
  default     = 60
}

variable "disk_used_pct" {
  description = "DB data disk usage alarm threshold, percent."
  type        = number
  default     = 80
}

variable "alert_email" {
  description = "Optional e-mail for alarm (and budget) notifications. Personal data: pass with TF_VAR_alert_email, never in tfvars."
  type        = string
  default     = ""
}

variable "enable_budget" {
  description = "Create the AWS Budgets alert (the Learner Lab may deny it)."
  type        = bool
  default     = false
}
