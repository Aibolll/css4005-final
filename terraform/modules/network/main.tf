# VPC with 3 tiers x 2 AZs = 6 subnets, all carved from the variant CIDR.
#
# Subnet plan for 10.204.0.0/16 (/24 each, cidrsubnet(vpc_cidr, 8, N)):
#   tier    | zone a (N)        | zone b (N)        | route
#   public  | 10.204.0.0/24  (0) | 10.204.1.0/24  (1) | 0.0.0.0/0 -> Internet Gateway
#   app     | 10.204.10.0/24 (10)| 10.204.11.0/24 (11)| 0.0.0.0/0 -> NAT Gateway
#   db      | 10.204.20.0/24 (20)| 10.204.21.0/24 (21)| 0.0.0.0/0 -> NAT Gateway
# The gaps (2-9, 12-19, 22+) leave room for a third AZ or more tiers.

locals {
  # Second number of the /24: tier base + AZ index.
  tier_netnum_base = {
    public = 0
    app    = 10
    db     = 20
  }

  # "public-a" => { tier, az, az_index, cidr }
  subnets = merge([
    for tier, base in local.tier_netnum_base : {
      for idx, az in var.availability_zones :
      "${tier}-${substr(az, -1, 1)}" => {
        tier     = tier
        az       = az
        az_index = idx
        cidr     = cidrsubnet(var.vpc_cidr, 8, base + idx)
      }
    }
  ]...)

  az_letters = [for az in var.availability_zones : substr(az, -1, 1)]

  nat_count = var.single_nat_gateway ? 1 : length(var.availability_zones)
}

# ---------------------------------------------------------------------------
# VPC + Internet Gateway
# ---------------------------------------------------------------------------

resource "aws_vpc" "this" {
  cidr_block = var.vpc_cidr

  # DNS is needed by SSM Session Manager, the S3 endpoint and k3s.
  enable_dns_support   = true
  enable_dns_hostnames = true

  tags = {
    Name = "${var.name_prefix}-vpc"
  }
}

# Lock down the VPC's default security group (it allows all traffic between
# its members by default). Nothing uses it; all instances get our own SGs.
resource "aws_default_security_group" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-default-sg-locked"
  }
}

resource "aws_internet_gateway" "this" {
  vpc_id = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-igw"
  }
}

# ---------------------------------------------------------------------------
# Subnets
# ---------------------------------------------------------------------------

resource "aws_subnet" "this" {
  for_each = local.subnets

  vpc_id            = aws_vpc.this.id
  cidr_block        = each.value.cidr
  availability_zone = each.value.az

  # Nothing gets a public IP automatically, not even in the public tier:
  # only the ALB and the NAT (Elastic IP) are reachable from the internet.
  map_public_ip_on_launch = false

  tags = {
    Name = "${var.name_prefix}-${each.key}"
    Tier = each.value.tier
  }
}

# ---------------------------------------------------------------------------
# NAT Gateway (egress for the app and db tiers)
# ---------------------------------------------------------------------------

resource "aws_eip" "nat" {
  count  = local.nat_count
  domain = "vpc"

  tags = {
    Name = "${var.name_prefix}-nat-eip-${local.az_letters[count.index]}"
  }

  depends_on = [aws_internet_gateway.this]
}

resource "aws_nat_gateway" "this" {
  count = local.nat_count

  allocation_id = aws_eip.nat[count.index].id
  subnet_id     = aws_subnet.this["public-${local.az_letters[count.index]}"].id

  tags = {
    Name = "${var.name_prefix}-nat-${local.az_letters[count.index]}"
  }

  depends_on = [aws_internet_gateway.this]
}

# ---------------------------------------------------------------------------
# Route tables
# ---------------------------------------------------------------------------

# Public tier: default route to the Internet Gateway.
resource "aws_route_table" "public" {
  vpc_id = aws_vpc.this.id

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.this.id
  }

  tags = {
    Name = "${var.name_prefix}-rt-public"
  }
}

# Private tiers: one route table per AZ, shared by the app and db subnets of
# that AZ. With single_nat_gateway = true both point at the NAT in zone a;
# switching to false gives each AZ its own NAT with no other code change.
resource "aws_route_table" "private" {
  count  = length(var.availability_zones)
  vpc_id = aws_vpc.this.id

  route {
    cidr_block     = "0.0.0.0/0"
    nat_gateway_id = aws_nat_gateway.this[var.single_nat_gateway ? 0 : count.index].id
  }

  tags = {
    Name = "${var.name_prefix}-rt-private-${local.az_letters[count.index]}"
  }
}

resource "aws_route_table_association" "this" {
  for_each = local.subnets

  subnet_id = aws_subnet.this[each.key].id
  route_table_id = (
    each.value.tier == "public"
    ? aws_route_table.public.id
    : aws_route_table.private[each.value.az_index].id
  )
}

# ---------------------------------------------------------------------------
# S3 Gateway endpoint (free)
# ---------------------------------------------------------------------------
# Traffic from the private tiers to S3 (DB backups, attachments, and ECR image
# layers, which ECR stores in S3) stays inside AWS and skips the NAT, so we
# do not pay NAT data processing ($0.045/GB) for it.
resource "aws_vpc_endpoint" "s3" {
  vpc_id            = aws_vpc.this.id
  service_name      = "com.amazonaws.${data.aws_region.current.region}.s3"
  vpc_endpoint_type = "Gateway"
  route_table_ids   = aws_route_table.private[*].id

  tags = {
    Name = "${var.name_prefix}-vpce-s3"
  }
}

data "aws_region" "current" {}
