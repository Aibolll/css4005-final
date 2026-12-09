output "primary_ip" {
  description = "Private IP of the PostgreSQL primary (app DB_HOST)."
  value       = local.node_ips["primary"]
}

output "replica_ip" {
  description = "Private IP of the PostgreSQL replica (read-only; failover target)."
  value       = local.node_ips["replica"]
}

output "instance_ids" {
  description = "role -> EC2 instance ID (for SSM sessions and drills)."
  value       = { for k, i in aws_instance.db : k => i.id }
}

output "data_volume_ids" {
  description = "role -> data EBS volume ID."
  value       = { for k, v in aws_ebs_volume.pgdata : k => v.id }
}

output "db_name" {
  description = "Application database name."
  value       = var.db_name
}

output "ami" {
  description = "AMI used for the DB nodes."
  value       = "${data.aws_ami.ubuntu.id} (${data.aws_ami.ubuntu.name})"
}
