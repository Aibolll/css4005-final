variable "name_prefix" {
  description = "Prefix for every resource name (variant resource_prefix)."
  type        = string
}

variable "vpc_cidr" {
  description = "VPC CIDR (/16). Subnets are /24s carved from it."
  type        = string
}

variable "availability_zones" {
  description = "Two AZs; index 0 = zone a, index 1 = zone b."
  type        = list(string)
}

variable "single_nat_gateway" {
  description = "true: one NAT in zone a serves both zones (cheaper). false: one NAT per zone."
  type        = bool
  default     = true
}

variable "ingress_node_port" {
  description = "NodePort on the k3s nodes that the ALB sends traffic to (Traefik ingress)."
  type        = number
}

variable "db_port" {
  description = "PostgreSQL port."
  type        = number
  default     = 5432
}
