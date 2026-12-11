variable "name_prefix" {
  description = "Prefix for every resource name (variant resource_prefix)."
  type        = string
}

variable "vpc_id" {
  description = "VPC id (target group, step 5)."
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR: Traefik trusts X-Forwarded-* only from inside the VPC (the ALB)."
  type        = string
}

variable "app_subnet_ids" {
  description = "App subnets [zone a, zone b]: server in [0], agents in both."
  type        = list(string)
}

variable "app_subnet_cidrs" {
  description = "App subnet CIDRs; the server gets host .10 of the first one."
  type        = list(string)
}

variable "public_subnet_ids" {
  description = "Public subnets for the ALB (step 5)."
  type        = list(string)
}

variable "app_security_group_id" {
  description = "sg-app (NodePort from sg-alb, k3s ports inside the group)."
  type        = string
}

variable "alb_security_group_id" {
  description = "sg-alb (80/443 from the internet) - step 5."
  type        = string
}

variable "instance_profile_name" {
  description = "Learner Lab: LabInstanceProfile (no IAM resources may be created)."
  type        = string
}

variable "kms_key_arn" {
  description = "CMK for root disks and the ECR repository."
  type        = string
}

variable "bucket_name" {
  description = "Private bucket: node scripts (scripts/k3s/), manifests (deploy/k8s/), k3s version (state/)."
  type        = string
}

variable "secret_names" {
  description = "Secrets Manager NAMES (never values): k3s_token, app_secret_key, db_app_rw, ..."
  type        = map(string)
}

variable "manifests_dir" {
  description = "Local path of the Kubernetes manifests (repo k8s/)."
  type        = string
}

variable "instance_type" {
  description = "k3s server and agent type (lab: nano..large)."
  type        = string
}

variable "root_volume_size_gb" {
  description = "Root disk of k3s nodes (OS + container images)."
  type        = number
  default     = 20
}

variable "agent_min_size" {
  description = "ASG min (assignment >= 2)."
  type        = number
}

variable "agent_desired_size" {
  description = "ASG desired at creation."
  type        = number
}

variable "agent_max_size" {
  description = "ASG max (lab instance limit: <= 4)."
  type        = number

  validation {
    condition     = var.agent_max_size <= 4
    error_message = "Learner Lab: at most 4 agents (9 running instances in the account)."
  }
}

variable "k3s_channel" {
  description = "k3s release channel for the SERVER install; agents install exactly the server's version (read from S3)."
  type        = string
  default     = "stable"
}

variable "ingress_node_port" {
  description = "Traefik web NodePort (ALB target port)."
  type        = number
}

variable "db_host" {
  description = "PostgreSQL primary private IP (ConfigMap DB_URL); changed by the failover drill."
  type        = string
}

variable "db_name" {
  description = "Application database name."
  type        = string
  default     = "campus"
}

variable "app_name" {
  description = "APP_NAME (variant theme)."
  type        = string
}

variable "app_owner" {
  description = "APP_OWNER shown by the app."
  type        = string
}

variable "hpa_cpu_target" {
  description = "HPA average CPU utilisation target in % (variant: 50)."
  type        = number
}

variable "password_min_length" {
  description = "App password checker minimum length (variant: 13)."
  type        = number
}

variable "password_require_symbol" {
  description = "App password checker: symbol required? (variant: no)."
  type        = bool
}

variable "presign_expires_seconds" {
  description = "Lifetime of presigned download links (short: 5 min)."
  type        = number
  default     = 300
}

variable "egress_ready" {
  description = "module.network.egress_ready: nodes are created only after NAT + private routes exist."
  type        = string
}

variable "node_cpu_target" {
  description = "ASG target tracking: average agent CPU % (steady traffic: modest, below the 70 % alarm)."
  type        = number
  default     = 60

  validation {
    condition     = var.node_cpu_target >= 30 && var.node_cpu_target < 70
    error_message = "Keep the node CPU target below the CPU alarm (70 %)."
  }
}
