output "vpc_id" {
  description = "VPC ID."
  value       = aws_vpc.this.id
}

output "vpc_cidr" {
  description = "VPC CIDR."
  value       = aws_vpc.this.cidr_block
}

# Lists are ordered by AZ: [zone a, zone b].
output "public_subnet_ids" {
  description = "Public subnets (ALB, NAT)."
  value       = [for l in local.az_letters : aws_subnet.this["public-${l}"].id]
}

output "app_subnet_ids" {
  description = "App subnets (k3s server + agent ASG)."
  value       = [for l in local.az_letters : aws_subnet.this["app-${l}"].id]
}

output "db_subnet_ids" {
  description = "DB subnets (PostgreSQL primary in zone a, replica in zone b)."
  value       = [for l in local.az_letters : aws_subnet.this["db-${l}"].id]
}

output "subnet_plan" {
  description = "name -> tier / AZ / CIDR / subnet id."
  value = {
    for k, s in local.subnets : "${var.name_prefix}-${k}" => {
      tier = s.tier
      az   = s.az
      cidr = s.cidr
      id   = aws_subnet.this[k].id
    }
  }
}

output "alb_security_group_id" {
  description = "SG of the ALB."
  value       = aws_security_group.alb.id
}

output "app_security_group_id" {
  description = "SG of the k3s nodes."
  value       = aws_security_group.app.id
}

output "db_security_group_id" {
  description = "SG of the PostgreSQL nodes."
  value       = aws_security_group.db.id
}

output "nat_public_ips" {
  description = "Elastic IP(s) of the NAT Gateway(s)."
  value       = aws_eip.nat[*].public_ip
}

output "private_route_table_ids" {
  description = "Private route tables, one per AZ."
  value       = aws_route_table.private[*].id
}

output "app_subnet_cidrs" {
  description = "App subnet CIDRs ordered by AZ."
  value       = [for l in local.az_letters : aws_subnet.this["app-${l}"].cidr_block]
}

output "db_subnet_cidrs" {
  description = "DB subnet CIDRs ordered by AZ."
  value       = [for l in local.az_letters : aws_subnet.this["db-${l}"].cidr_block]
}
