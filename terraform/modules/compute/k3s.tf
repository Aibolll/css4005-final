# k3s cluster: one server (control plane) + agents in an Auto Scaling Group.
# Instance budget (lab max 9 running): server 1 + agents <= 4 + DB 2 = 7.

# --- k3s server -------------------------------------------------------------
# Fixed private IP so agents always find the API (10.204.10.10:6443), also after
# the lab stops/starts instances. Taint CriticalAddonsOnly=true:NoSchedule: app pods run only
# on the agents (the server keeps its 2 GB RAM for the control plane).
resource "aws_instance" "server" {
  ami                    = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  subnet_id              = var.app_subnet_ids[0]
  private_ip             = local.server_ip
  vpc_security_group_ids = [var.app_security_group_id]
  iam_instance_profile   = var.instance_profile_name # LabInstanceProfile: no keys on the node
  # No key pair and no public IP: shell access only through SSM Session Manager.

  user_data_base64 = base64gzip(templatefile("${path.module}/templates/k3s-node.sh.tftpl", merge(local.node_env, { role = "server" })))

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required" # IMDSv2 only
    http_put_response_hop_limit = 2          # pods (fluent-bit, app) reach IMDS through the node
  }

  root_block_device {
    volume_size = var.root_volume_size_gb
    volume_type = "gp3"
    encrypted   = true
    kms_key_id  = var.kms_key_arn
    tags = {
      Name = "${var.name_prefix}-k3s-server-root"
    }
  }

  monitoring = false # basic 5-min metrics are free

  tags = {
    Name = "${var.name_prefix}-k3s-server"
    Role = "k3s-server"
  }

  # Scripts must be in S3 before the first boot.
  depends_on = [terraform_data.network_egress, aws_s3_object.k3s_scripts, aws_s3_object.k8s_manifests]

  lifecycle {
    # A newer AMI or edited user data must not silently replace the control plane.
    ignore_changes = [ami, user_data_base64]
  }
}

# --- k3s agents ---------------------------------------------------------------
resource "aws_launch_template" "agent" {
  name        = "${var.name_prefix}-lt-k3s-agent"
  description = "k3s agent (joins ${local.server_ip}:6443 with the token from Secrets Manager)"

  image_id               = data.aws_ami.ubuntu.id
  instance_type          = var.instance_type
  vpc_security_group_ids = [var.app_security_group_id]

  iam_instance_profile {
    name = var.instance_profile_name
  }

  user_data = base64gzip(templatefile("${path.module}/templates/k3s-node.sh.tftpl", merge(local.node_env, { role = "agent" })))

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 2
    instance_metadata_tags      = "enabled"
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

  monitoring {
    enabled = false
  }

  tag_specifications {
    resource_type = "instance"
    tags = merge(data.aws_default_tags.current.tags, {
      Name = "${var.name_prefix}-k3s-agent"
      Role = "k3s-agent"
    })
  }

  tag_specifications {
    resource_type = "volume"
    tags = merge(data.aws_default_tags.current.tags, {
      Name = "${var.name_prefix}-k3s-agent-root"
    })
  }

  tags = {
    Name = "${var.name_prefix}-lt-k3s-agent"
  }

  depends_on = [terraform_data.network_egress]
}

resource "aws_autoscaling_group" "agents" {
  name                = "${var.name_prefix}-asg-k3s-agents"
  vpc_zone_identifier = var.app_subnet_ids # app-a (us-east-1a) + app-b (us-east-1b)
  min_size            = var.agent_min_size
  desired_capacity    = var.agent_desired_size
  max_size            = var.agent_max_size

  # EC2 status checks only. An ELB health check would replace healthy nodes
  # whenever /readyz fails for app reasons (e.g. DB down): wrong layer.
  health_check_type         = "EC2"
  health_check_grace_period = 300
  default_instance_warmup   = 300

  launch_template {
    id      = aws_launch_template.agent.id
    version = aws_launch_template.agent.latest_version
  }

  # 1-minute group metrics are free; they feed the "nodes" dashboard (step 6).
  enabled_metrics = [
    "GroupDesiredCapacity",
    "GroupInServiceInstances",
    "GroupMinSize",
    "GroupMaxSize",
    "GroupTotalInstances",
  ]

  # Agents need the server (join) and the scripts in S3.
  depends_on = [terraform_data.network_egress, aws_instance.server]

  tag {
    key                 = "Name"
    value               = "${var.name_prefix}-k3s-agent"
    propagate_at_launch = true
  }

  dynamic "tag" {
    for_each = data.aws_default_tags.current.tags
    content {
      key                 = tag.key
      value               = tag.value
      propagate_at_launch = true
    }
  }

  lifecycle {
    # Node scaling (step 5 policy) changes desired_capacity at run time; the target
    # group is attached by aws_autoscaling_attachment (alb.tf), not here.
    ignore_changes = [desired_capacity, target_group_arns, load_balancers]
  }
}

# Explicit ordering: a node in a private subnet downloads apt packages, the AWS
# CLI and installers at first boot through the NAT. Referencing only subnet_id
# would let Terraform start it before the NAT/route exist (boot would fail).
resource "terraform_data" "network_egress" {
  input = var.egress_ready
}
