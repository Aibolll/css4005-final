# Root module: wires the platform modules together.
# Build order (one step at a time, each with evidence):
#   network -> security (secrets/KMS) + storage -> database -> compute (k3s + ALB)
#   -> monitoring
# Modules marked "skeleton" have no resources yet: they only accept inputs,
# so `terraform validate` passes while the platform is built step by step.

locals {
  name_prefix = var.resource_prefix
}

# Step 1 (DONE): VPC, 6 subnets, IGW, one NAT, route tables, S3 gateway
# endpoint, chained security groups, NACL on the db subnets.
module "network" {
  source = "./modules/network"

  name_prefix        = local.name_prefix
  vpc_cidr           = var.vpc_cidr
  availability_zones = var.availability_zones
  single_nat_gateway = var.single_nat_gateway
  ingress_node_port  = var.ingress_node_port
}

# Step 2 (DONE): KMS key, generated passwords in Secrets Manager (DB users,
# SECRET_KEY, k3s token), LabInstanceProfile name (no IAM resources in the lab).
module "security" {
  source = "./modules/security"

  name_prefix             = local.name_prefix
  password_min_length     = var.password_min_length
  password_require_symbol = var.password_require_symbol
}

# Step 2 (DONE): private, versioned, KMS-encrypted S3 bucket for attachments
# (items/) and DB logical backups (backups/), lifecycle = 14 days.
module "storage" {
  source = "./modules/storage"

  name_prefix           = local.name_prefix
  kms_key_arn           = module.security.kms_key_arn
  backup_retention_days = var.backup_retention_days

  # Lab: destroy every session, so a non-empty versioned bucket must be deletable.
  force_destroy = true
}

# Step 3 (DONE): self-hosted PostgreSQL primary (zone a) + streaming replica
# (zone b) on EC2 in the db subnets; credcheck password policy; pg_dump to S3 +
# EBS snapshots every 15 min (RPO), 14-day retention; restore/failover scripts.
module "database" {
  source = "./modules/database"

  name_prefix           = local.name_prefix
  availability_zones    = var.availability_zones
  db_subnet_ids         = module.network.db_subnet_ids
  db_subnet_cidrs       = module.network.db_subnet_cidrs
  app_subnet_cidrs      = module.network.app_subnet_cidrs
  db_security_group_id  = module.network.db_security_group_id
  instance_type         = var.db_instance_type
  instance_profile_name = module.security.instance_profile_name
  kms_key_arn           = module.security.kms_key_arn
  bucket_name           = module.storage.bucket_name
  secret_names          = module.security.secret_names
  postgres_version      = var.db_postgres_version

  password_min_length     = var.password_min_length
  password_require_symbol = var.password_require_symbol
  backup_interval_minutes = var.rpo_minutes
  rto_minutes             = var.rto_minutes
  backup_retention_days   = var.backup_retention_days
  data_volume_size_gb     = var.db_data_volume_size_gb
}

# Evidence only: temporary probes for "DB unreachable from the internet and the
# public tier" (net-11..14). Off by default; enable for one session with
#   terraform apply -var enable_network_probes=true
module "netprobe" {
  source = "./modules/netprobe"

  name_prefix           = local.name_prefix
  enabled               = var.enable_network_probes
  vpc_id                = module.network.vpc_id
  public_subnet_id      = module.network.public_subnet_ids[0]
  app_subnet_id         = module.network.app_subnet_ids[0]
  app_security_group_id = module.network.app_security_group_id
  instance_profile_name = module.security.instance_profile_name
}

# Step 4-5 (skeleton): ECR, k3s server + agent ASG, ALB + HTTPS.
module "compute" {
  source = "./modules/compute"

  name_prefix = local.name_prefix
}

# Step 7 (skeleton): dashboards, alarms, log groups, SNS.
module "monitoring" {
  source = "./modules/monitoring"

  name_prefix = local.name_prefix
}
