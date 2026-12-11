# Root outputs. Only non-secret values: IDs, CIDRs, names.
# Anything secret added later must be marked sensitive = true.

output "vpc_id" {
  description = "ID of the platform VPC."
  value       = module.network.vpc_id
}

output "vpc_cidr" {
  description = "CIDR of the VPC (variant value)."
  value       = module.network.vpc_cidr
}

output "subnet_plan" {
  description = "Subnet name -> tier, AZ, CIDR. Paste into REPORT.md section 3."
  value       = module.network.subnet_plan
}

output "security_group_ids" {
  description = "Security groups of the three tiers."
  value = {
    alb = module.network.alb_security_group_id
    app = module.network.app_security_group_id
    db  = module.network.db_security_group_id
  }
}

output "nat_public_ips" {
  description = "Public IP(s) of the NAT Gateway(s): egress address of the private tiers."
  value       = module.network.nat_public_ips
}

# --- Step 2: security + storage (names/ARNs only, never secret values) -------

output "kms_alias" {
  description = "Alias of the platform KMS key."
  value       = module.security.kms_alias
}

output "secret_names" {
  description = "Secrets Manager names: DB users, SECRET_KEY, k3s token. Values are NOT output."
  value       = module.security.secret_names
}

output "instance_profile_name" {
  description = "Instance profile used by every EC2 (Learner Lab: LabInstanceProfile)."
  value       = module.security.instance_profile_name
}

output "bucket_name" {
  description = "S3 bucket for attachments (items/) and DB backups (backups/)."
  value       = module.storage.bucket_name
}

# --- Step 3: database ------------------------------------------------------------

output "db_primary_ip" {
  description = "PostgreSQL primary (app DB_HOST)."
  value       = module.database.primary_ip
}

output "db_replica_ip" {
  description = "PostgreSQL replica (failover target)."
  value       = module.database.replica_ip
}

output "db_instance_ids" {
  description = "DB instance IDs for SSM: aws ssm start-session --target <id>."
  value       = module.database.instance_ids
}

output "db_ami" {
  description = "AMI of the DB nodes."
  value       = module.database.ami
}

output "probe_instance_ids" {
  description = "Temporary network probes (only with enable_network_probes = true)."
  value       = module.netprobe.instance_ids
}

output "ecr_repository_url" {
  description = "ECR repository for the app image (tag = git SHA)."
  value       = module.compute.ecr_repository_url
}

output "k3s_server_id" {
  description = "k3s server instance (SSM target: deploy.sh, rollback.sh, kubectl)."
  value       = module.compute.k3s_server_id
}

output "k3s_agent_asg_name" {
  description = "Auto Scaling Group of the k3s agents."
  value       = module.compute.agent_asg_name
}

output "alb_url" {
  description = "Public URL of the app (self-signed certificate: curl -k / browser warning)."
  value       = "https://${module.compute.alb_dns_name}"
}

output "dashboard_url" {
  description = "CloudWatch dashboard."
  value       = module.monitoring.dashboard_url
}

output "alarm_names" {
  description = "All CloudWatch alarm names."
  value       = module.monitoring.alarm_names
}
