# All inputs of the platform. Values live in ONE file: terraform.tfvars
# (variant values + lab settings, no secrets). Validations enforce both the
# personal variant and the hard Learner Lab limits, so a typo fails at
# `terraform plan` instead of costing money or getting the account disabled.

# ---------------------------------------------------------------------------
# Personal variant (from the instructor; never change)
# ---------------------------------------------------------------------------

variable "resource_prefix" {
  description = "Variant resource_prefix: start of every resource name and the Project tag."
  type        = string

  validation {
    condition     = can(regex("^[a-z0-9-]{3,32}$", var.resource_prefix))
    error_message = "resource_prefix: lowercase letters, digits and dashes, 3-32 chars."
  }
}

variable "app_name" {
  description = "Variant theme, shown as APP_NAME by the app."
  type        = string
}

variable "item_type" {
  description = "What the app's items represent in this variant."
  type        = string
}

variable "app_owner" {
  description = "APP_OWNER shown on / and /info: student name and ID (not a secret)."
  type        = string
}

variable "vpc_cidr" {
  description = "Variant vpc_cidr. All 6 subnets are carved from it."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.vpc_cidr)) && endswith(var.vpc_cidr, "/16")
    error_message = "vpc_cidr must be a valid /16, e.g. 10.204.0.0/16."
  }
}

variable "traffic_pattern" {
  description = "Variant traffic_pattern: decides the node scaling policy type."
  type        = string

  validation {
    condition     = contains(["steady", "spiky", "scheduled-peaks"], var.traffic_pattern)
    error_message = "traffic_pattern must be steady, spiky or scheduled-peaks."
  }
}

variable "rpo_minutes" {
  description = "Variant RPO in minutes: backups/snapshots must run at least this often."
  type        = number
}

variable "rto_minutes" {
  description = "Variant RTO in minutes: restore and failover drills must finish within it."
  type        = number
}

variable "monthly_budget_usd" {
  description = "Variant budget cap in USD (budget alert / lab spend tracking)."
  type        = number
}

variable "db_engine" {
  description = "Variant db_engine (self-hosted on VMs, never RDS)."
  type        = string

  validation {
    condition     = contains(["postgresql", "mysql"], var.db_engine)
    error_message = "db_engine must be postgresql or mysql."
  }
}

variable "clickhouse_required" {
  description = "Variant clickhouse_required."
  type        = bool
}

variable "cluster_type" {
  description = "Variant cluster type."
  type        = string

  validation {
    condition     = contains(["k3s-on-autoscaled-vms", "k3s-fixed-3-nodes", "managed-k8s-if-credits"], var.cluster_type)
    error_message = "Unknown cluster type."
  }
}

variable "hpa_cpu_target" {
  description = "Variant HPA CPU target, percent."
  type        = number
}

variable "password_min_length" {
  description = "Variant password policy: minimum length (DB, app checker, CI test)."
  type        = number

  validation {
    condition     = var.password_min_length >= 12 && var.password_min_length <= 16
    error_message = "password_min_length must be 12-16."
  }
}

variable "password_require_symbol" {
  description = "Variant password policy: whether a symbol is required."
  type        = bool
}

variable "alert_cpu_pct" {
  description = "Variant CPU alarm threshold, percent."
  type        = number
}

variable "alert_5xx_per_min" {
  description = "Variant 5xx alarm threshold, responses per minute."
  type        = number
}

variable "backup_retention_days" {
  description = "Variant retention for snapshots and logical backups, days."
  type        = number
}

# ---------------------------------------------------------------------------
# Learner Lab / platform settings
# ---------------------------------------------------------------------------

variable "aws_region" {
  description = "Learner Lab allows only us-east-1 or us-west-2."
  type        = string

  validation {
    condition     = contains(["us-east-1", "us-west-2"], var.aws_region)
    error_message = "Learner Lab: region must be us-east-1 or us-west-2."
  }
}

variable "availability_zones" {
  description = "Exactly two AZs of the region (zone a and zone b)."
  type        = list(string)

  validation {
    condition     = length(var.availability_zones) == 2
    error_message = "Exactly 2 availability zones are required."
  }
}

variable "environment" {
  description = "Environment name used in tags."
  type        = string
  default     = "lab"
}

variable "single_nat_gateway" {
  description = "true = one NAT Gateway for both AZs (cheap, ADR-001); false = one per AZ (HA)."
  type        = bool
  default     = true
}

variable "ingress_node_port" {
  description = "NodePort of the k3s ingress (Traefik) that the ALB forwards to."
  type        = number
  default     = 30080

  validation {
    condition     = var.ingress_node_port >= 30000 && var.ingress_node_port <= 32767
    error_message = "ingress_node_port must be in the Kubernetes NodePort range 30000-32767."
  }
}

variable "k3s_instance_type" {
  description = "Instance type for the k3s server and agents."
  type        = string
  default     = "t3.small"

  validation {
    condition     = can(regex("^t3a?\\.(nano|micro|small|medium|large)$", var.k3s_instance_type))
    error_message = "Learner Lab allows only nano..large; use t3/t3a."
  }
}

variable "db_instance_type" {
  description = "Instance type for the PostgreSQL primary and replica."
  type        = string
  default     = "t3.small"

  validation {
    condition     = can(regex("^t3a?\\.(nano|micro|small|medium|large)$", var.db_instance_type))
    error_message = "Learner Lab allows only nano..large; use t3/t3a."
  }
}

variable "k3s_agent_min_size" {
  description = "ASG min size for k3s agents (assignment: >= 2)."
  type        = number
  default     = 2

  validation {
    condition     = var.k3s_agent_min_size >= 2
    error_message = "Assignment requires at least 2 agent nodes."
  }
}

variable "k3s_agent_desired_size" {
  description = "ASG desired size for k3s agents."
  type        = number
  default     = 2
}

variable "k3s_agent_max_size" {
  description = "ASG max size for k3s agents. Lab hard limit: 9 running instances; 1 server + 4 agents + 2 DB = 7."
  type        = number
  default     = 4

  validation {
    condition     = var.k3s_agent_max_size <= 4
    error_message = "Learner Lab: k3s_agent_max_size must be <= 4 (max 9 running instances in the account)."
  }
}

variable "enable_network_probes" {
  description = "Create 2 temporary t3.micro probes for the DB-unreachable test (evidence sessions only)."
  type        = bool
  default     = false
}

variable "db_postgres_version" {
  description = "PostgreSQL major version (PGDG packages on Ubuntu 24.04)."
  type        = number
  default     = 17
}

variable "db_data_volume_size_gb" {
  description = "Size of the separate EBS data disk of each DB node (gp3, lab max 100 GB)."
  type        = number
  default     = 10

  validation {
    condition     = var.db_data_volume_size_gb >= 1 && var.db_data_volume_size_gb <= 100
    error_message = "Learner Lab: EBS volumes must be <= 100 GB."
  }
}

variable "alert_email" {
  description = "Optional e-mail for alarm/budget notifications. Personal data: export TF_VAR_alert_email, never put it in tfvars."
  type        = string
  default     = ""
}

variable "enable_budget" {
  description = "Try the $15 AWS Budgets alert (may be denied in the Learner Lab)."
  type        = bool
  default     = false
}
