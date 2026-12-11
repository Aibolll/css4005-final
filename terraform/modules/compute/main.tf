# Step 4: container registry + k3s cluster on autoscaled VMs (variant
# cluster = k3s-on-autoscaled-vms). See docs/adr/0005-k3s-on-asg.md.
#
#   ecr.tf      ECR repository (immutable tags, scan on push, KMS)
#   k3s.tf      k3s SERVER (one EC2, fixed private IP) + AGENTS (launch template + ASG,
#               min 2 / max 4 over both app subnets = both zones)
#   scripts.tf  node scripts + Kubernetes manifests uploaded to the private bucket
#   alb.tf      (step 5) ALB, HTTPS, target group -> Traefik NodePort
#
# No secrets in this module: user data carries only secret NAMES. Nodes read the
# k3s join token from Secrets Manager at boot with LabInstanceProfile.

data "aws_default_tags" "current" {}
data "aws_region" "current" {}

# Same OS as the DB nodes: Ubuntu 24.04 LTS (official Canonical AMI).
data "aws_ami" "ubuntu" {
  most_recent = true
  owners      = ["099720109477"]

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}

locals {
  region    = data.aws_region.current.region
  server_ip = cidrhost(var.app_subnet_cidrs[0], 10) # 10.204.10.10

  # Non-secret settings for the nodes and for deploy.sh (rendered into the
  # ConfigMap at deploy time). Secret values are NEVER here, only their names.
  node_env = {
    name_prefix          = var.name_prefix
    region               = local.region
    bucket               = var.bucket_name
    vpc_cidr             = var.vpc_cidr
    server_ip            = local.server_ip
    k3s_channel          = var.k3s_channel
    node_port            = var.ingress_node_port
    ecr_repo_url         = aws_ecr_repository.app.repository_url
    secret_k3s_token     = var.secret_names["k3s_token"]
    secret_app_key       = var.secret_names["app_secret_key"]
    secret_db_app_rw     = var.secret_names["db_app_rw"]
    db_host              = var.db_host
    db_name              = var.db_name
    app_name             = var.app_name
    app_owner            = var.app_owner
    hpa_cpu_target       = var.hpa_cpu_target
    password_min_length  = var.password_min_length
    password_require_sym = var.password_require_symbol
    presign_seconds      = var.presign_expires_seconds
  }
}
