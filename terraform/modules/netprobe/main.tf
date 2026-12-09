# Temporary network probes for the "DB is unreachable" evidence (REPORT section 3).
# Created only with enabled = true and destroyed with everything else.
#
#   probe-public : PUBLIC subnet, PUBLIC IP, own SG (no inbound at all).
#                  Plays "the internet / the public tier": tries 10.204.2x.10:5432
#                  -> must TIME OUT (sg-db accepts only sg-app; NACL rule 190 denies).
#   probe-app    : APP subnet, sg-app (same as a k3s node) -> must CONNECT.
#                  Positive control: shows the test itself works.
#
# Access is through SSM only (no SSH, no key pair). Cost: 2 x t3.micro ~ $0.021/h + public IPv4 $0.005/h.

data "aws_ami" "al2023" {
  count       = var.enabled ? 1 : 0
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["al2023-ami-2023.*-x86_64"]
  }
}

resource "aws_security_group" "probe_public" {
  count       = var.enabled ? 1 : 0
  name        = "${var.name_prefix}-sg-probe-public"
  description = "Temporary probe in the public tier: no inbound, outbound for SSM and the 5432 test"
  vpc_id      = var.vpc_id

  tags = {
    Name = "${var.name_prefix}-sg-probe-public"
    Tier = "public"
  }
}

#trivy:ignore:AVD-AWS-0104 -- temporary probe: must be able to TRY any destination
resource "aws_vpc_security_group_egress_rule" "probe_public_all" {
  count             = var.enabled ? 1 : 0
  security_group_id = aws_security_group.probe_public[0].id
  description       = "Probe: outbound to anywhere (SSM over 443 and the 5432 reachability test)"
  ip_protocol       = "-1"
  cidr_ipv4         = "0.0.0.0/0"

  tags = {
    Name = "${var.name_prefix}-sg-probe-public-out-all"
  }
}

locals {
  probes = var.enabled ? {
    public = { subnet = var.public_subnet_id, sg = aws_security_group.probe_public[0].id, public_ip = true }
    app    = { subnet = var.app_subnet_id, sg = var.app_security_group_id, public_ip = false }
  } : {}
}

resource "aws_instance" "probe" {
  for_each = local.probes

  ami                         = data.aws_ami.al2023[0].id
  instance_type               = var.instance_type
  subnet_id                   = each.value.subnet
  vpc_security_group_ids      = [each.value.sg]
  associate_public_ip_address = each.value.public_ip
  iam_instance_profile        = var.instance_profile_name

  metadata_options {
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }

  root_block_device {
    volume_type = "gp3"
    volume_size = 8
    encrypted   = true
  }

  tags = {
    Name = "${var.name_prefix}-probe-${each.key}"
    Tier = each.key == "public" ? "public" : "app"
    Role = "netprobe"
  }
}
