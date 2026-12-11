# Self-hosted PostgreSQL (NOT RDS, NOT in Kubernetes):
#   primary : db subnet zone a, fixed private IP <db-a>.10
#   replica : db subnet zone b, fixed private IP <db-b>.10, async streaming replication
#
# Both nodes come from ONE launch template. The role is the EC2 tag DbRole,
# which the boot script reads from instance metadata. Each node has a separate,
# KMS-encrypted gp3 data disk mounted at /var/lib/postgresql.
# No public IP, no SSH key, no port 22: access is through SSM Session Manager only.

data "aws_default_tags" "current" {}
data "aws_region" "current" {}

# Ubuntu 24.04 LTS (Canonical's official AMIs, owner 099720109477): PGDG apt
# repo has PostgreSQL 17 + credcheck as packages, SSM agent is preinstalled,
# unattended security upgrades are on by default. See REPORT section 7.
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
  nodes = {
    primary = { az_index = 0 }
    replica = { az_index = 1 }
  }

  node_ips = {
    for role, n in local.nodes : role => cidrhost(var.db_subnet_cidrs[n.az_index], var.host_number)
  }

  user_data = templatefile("${path.module}/templates/user-data.sh.tftpl", {
    name_prefix          = var.name_prefix
    region               = data.aws_region.current.region
    bucket               = var.bucket_name
    db_name              = var.db_name
    pg_version           = var.postgres_version
    primary_ip           = local.node_ips["primary"]
    replica_ip           = local.node_ips["replica"]
    app_cidrs            = join(" ", var.app_subnet_cidrs)
    db_cidrs             = join(" ", var.db_subnet_cidrs)
    password_min_length  = var.password_min_length
    password_min_special = var.password_require_symbol ? 1 : 0
    backup_interval_min  = var.backup_interval_minutes
    retention_days       = var.backup_retention_days
    rto_minutes          = var.rto_minutes
    # Secret NAMES only. The values are fetched at boot with the instance profile.
    secret_admin      = var.secret_names["db_admin"]
    secret_app_rw     = var.secret_names["db_app_rw"]
    secret_app_ro     = var.secret_names["db_app_ro"]
    secret_replicator = var.secret_names["db_replicator"]
  })
}

resource "aws_launch_template" "db" {
  name        = "${var.name_prefix}-lt-db"
  description = "PostgreSQL node (primary or replica by DbRole tag)"

  image_id      = data.aws_ami.ubuntu.id
  instance_type = var.instance_type

  # Learner Lab: the existing profile. Never access keys on the server.
  iam_instance_profile {
    name = var.instance_profile_name
  }

  # Security group is set on the instance (see aws_instance.db): with a fixed
  # private_ip, AWS rejects template-level SGs (InvalidParameterCombination).

  # gzip keeps user data far below the 16 KB limit; cloud-init unpacks it.
  user_data = base64gzip(local.user_data)

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2 only (protects against SSRF)
    http_put_response_hop_limit = 1
    instance_metadata_tags      = "enabled" # the boot script reads its DbRole tag
  }

  block_device_mappings {
    device_name = data.aws_ami.ubuntu.root_device_name

    ebs {
      volume_size           = var.root_volume_size_gb
      volume_type           = "gp3"
      encrypted             = true
      kms_key_id            = var.kms_key_arn
      delete_on_termination = true
    }
  }

  # Basic 5-minute CloudWatch metrics are free; detailed monitoring is not.
  monitoring {
    enabled = false
  }

  tag_specifications {
    resource_type = "volume"
    tags = merge(data.aws_default_tags.current.tags, {
      Name = "${var.name_prefix}-db-root"
      Tier = "db"
    })
  }

  tags = {
    Name = "${var.name_prefix}-lt-db"
  }
}

resource "aws_instance" "db" {
  for_each = local.nodes

  launch_template {
    id      = aws_launch_template.db.id
    version = aws_launch_template.db.latest_version
  }

  subnet_id              = var.db_subnet_ids[each.value.az_index]
  private_ip             = local.node_ips[each.key]
  vpc_security_group_ids = [var.db_security_group_id]
  # No public IP: the db subnets have map_public_ip_on_launch = false.

  tags = {
    Name   = "${var.name_prefix}-db-${each.key}"
    Tier   = "db"
    DbRole = each.key
  }

  lifecycle {
    # A new Ubuntu AMI or template version must NOT silently replace a running
    # database. DbRole is changed by failover.sh.
    # user_data comes from the launch template; the provider would otherwise
    # try to "remove" it, which stops and starts the DB node.
    ignore_changes = [launch_template, user_data, tags["DbRole"], tags_all["DbRole"]]
  }

  # The boot script downloads the scripts from S3, so they must be there first.
  depends_on = [terraform_data.network_egress, aws_s3_object.db_scripts]
}

# --- Separate data disk per node -------------------------------------------------

resource "aws_ebs_volume" "pgdata" {
  for_each = local.nodes

  availability_zone = var.availability_zones[each.value.az_index]
  size              = var.data_volume_size_gb
  type              = "gp3"
  encrypted         = true
  kms_key_id        = var.kms_key_arn

  tags = {
    Name   = "${var.name_prefix}-db-${each.key}-data"
    Tier   = "db"
    Role   = "pgdata" # the boot and snapshot scripts find the disk by this tag
    Backup = "ebs-snapshot.sh every ${var.backup_interval_minutes} min, ${var.backup_retention_days} d"
  }
}

resource "aws_volume_attachment" "pgdata" {
  for_each = local.nodes

  device_name = "/dev/sdf"
  volume_id   = aws_ebs_volume.pgdata[each.key].id
  instance_id = aws_instance.db[each.key].id

  # On destroy, stop the instance first so the filesystem is unmounted cleanly.
  stop_instance_before_detaching = true
}

# Explicit ordering: a node in a private subnet downloads apt packages, the AWS
# CLI and installers at first boot through the NAT. Referencing only subnet_id
# would let Terraform start it before the NAT/route exist (boot would fail).
resource "terraform_data" "network_egress" {
  input = var.egress_ready
}
