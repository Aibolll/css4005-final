variable "name_prefix" {
  description = "Prefix for every resource name (variant resource_prefix)."
  type        = string
}

variable "enabled" {
  description = "Create the probes. false by default: they exist only during an evidence session."
  type        = bool
  default     = false
}

variable "vpc_id" {
  description = "VPC of the platform."
  type        = string
}

variable "public_subnet_id" {
  description = "Public subnet (zone a): the 'public tier / internet side' probe."
  type        = string
}

variable "app_subnet_id" {
  description = "App subnet (zone a): the positive-control probe with the app SG."
  type        = string
}

variable "app_security_group_id" {
  description = "SG of the app tier (the probe in the app subnet uses it, like a k3s node)."
  type        = string
}

variable "instance_profile_name" {
  description = "Instance profile for SSM (Learner Lab: LabInstanceProfile)."
  type        = string
}

variable "instance_type" {
  description = "Smallest useful type."
  type        = string
  default     = "t3.micro"
}
