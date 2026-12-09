# Network ACL on the two DB subnets: the SECOND, stateless layer.
#
# Security groups already allow 5432 only from the app SG. The NACL works at
# the subnet border and does not know about SGs, only CIDRs, so it repeats the
# rule in CIDR form: PostgreSQL only from the app and db subnets, explicit
# DENY for 5432 from anywhere else (this covers the public tier and the
# internet). If someone opens the DB SG by mistake, the NACL still blocks it.
#
# NACLs are STATELESS: replies are not allowed automatically, so we must
# allow the return traffic of connections the DB opens itself (packages,
# S3 backups, Secrets Manager, SSM) on the Linux ephemeral ports 32768-65535.
# These are replies only: nothing listens on those ports, and the DB SG
# (stateful) still rejects any new inbound connection that is not 5432 from
# the app tier. Rules are evaluated from the lowest number; first match wins.
# Traffic to the Amazon DNS resolver, IMDS and Time Sync is not filtered by NACLs.

locals {
  app_cidrs = [for k, s in local.subnets : s.cidr if s.tier == "app"]
  db_cidrs  = [for k, s in local.subnets : s.cidr if s.tier == "db"]
}

resource "aws_network_acl" "db" {
  vpc_id     = aws_vpc.this.id
  subnet_ids = [for k, s in local.subnets : aws_subnet.this[k].id if s.tier == "db"]

  tags = {
    Name = "${var.name_prefix}-nacl-db"
    Tier = "db"
  }
}

# --- Inbound -------------------------------------------------------------------

# 100, 101: PostgreSQL from the app subnets (k3s nodes).
resource "aws_network_acl_rule" "db_in_pg_from_app" {
  count = length(local.app_cidrs)

  network_acl_id = aws_network_acl.db.id
  egress         = false
  rule_number    = 100 + count.index
  rule_action    = "allow"
  protocol       = "tcp"
  cidr_block     = local.app_cidrs[count.index]
  from_port      = var.db_port
  to_port        = var.db_port
}

# 110, 111: PostgreSQL between the db subnets (streaming replication).
resource "aws_network_acl_rule" "db_in_pg_from_db" {
  count = length(local.db_cidrs)

  network_acl_id = aws_network_acl.db.id
  egress         = false
  rule_number    = 110 + count.index
  rule_action    = "allow"
  protocol       = "tcp"
  cidr_block     = local.db_cidrs[count.index]
  from_port      = var.db_port
  to_port        = var.db_port
}

# 190: explicit DENY of PostgreSQL from everywhere else
# (public subnets, rest of the VPC, internet).
resource "aws_network_acl_rule" "db_in_pg_deny_all" {
  network_acl_id = aws_network_acl.db.id
  egress         = false
  rule_number    = 190
  rule_action    = "deny"
  protocol       = "tcp"
  cidr_block     = "0.0.0.0/0"
  from_port      = var.db_port
  to_port        = var.db_port
}

# 200: return traffic for connections opened BY the DB nodes
# (NAT, S3 endpoint, replication replies). Ephemeral ports only.
#trivy:ignore:AVD-AWS-0105 -- stateless NACL needs this for replies; SG blocks new inbound
resource "aws_network_acl_rule" "db_in_ephemeral" {
  network_acl_id = aws_network_acl.db.id
  egress         = false
  rule_number    = 200
  rule_action    = "allow"
  protocol       = "tcp"
  cidr_block     = "0.0.0.0/0"
  from_port      = 32768
  to_port        = 65535
}

# Everything else inbound: implicit DENY (rule "*").

# --- Outbound ------------------------------------------------------------------

# 100: replies to clients inside the VPC (app nodes, replica) on their
# ephemeral ports. 1024+ because SNAT/kube-proxy may pick lower source ports.
resource "aws_network_acl_rule" "db_out_replies_vpc" {
  network_acl_id = aws_network_acl.db.id
  egress         = true
  rule_number    = 100
  rule_action    = "allow"
  protocol       = "tcp"
  cidr_block     = var.vpc_cidr
  from_port      = 1024
  to_port        = 65535
}

# 110, 111: replica -> primary on 5432 (new connections).
resource "aws_network_acl_rule" "db_out_pg_to_db" {
  count = length(local.db_cidrs)

  network_acl_id = aws_network_acl.db.id
  egress         = true
  rule_number    = 110 + count.index
  rule_action    = "allow"
  protocol       = "tcp"
  cidr_block     = local.db_cidrs[count.index]
  from_port      = var.db_port
  to_port        = var.db_port
}

# 120: HTTPS out (S3 backups, Secrets Manager, SSM agent, CloudWatch agent).
resource "aws_network_acl_rule" "db_out_https" {
  network_acl_id = aws_network_acl.db.id
  egress         = true
  rule_number    = 120
  rule_action    = "allow"
  protocol       = "tcp"
  cidr_block     = "0.0.0.0/0"
  from_port      = 443
  to_port        = 443
}

# 130: HTTP out (OS package mirrors).
resource "aws_network_acl_rule" "db_out_http" {
  network_acl_id = aws_network_acl.db.id
  egress         = true
  rule_number    = 130
  rule_action    = "allow"
  protocol       = "tcp"
  cidr_block     = "0.0.0.0/0"
  from_port      = 80
  to_port        = 80
}

# Everything else outbound: implicit DENY.
