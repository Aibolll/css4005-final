# Security groups: the first (stateful) firewall layer, chained BY REFERENCE:
#
#   internet --80/443--> [alb] --NodePort--> [app: k3s nodes] --5432--> [db]
#
# Each SG only accepts traffic from the SG of the tier in front of it
# (referenced_security_group_id), never from a CIDR of the whole VPC.
# The only 0.0.0.0/0 inbound rules in the whole platform are ALB 80 and 443.
# There is NO port 22 anywhere: shell access is through SSM Session Manager,
# which needs only outbound 443 from the instance.

resource "aws_security_group" "alb" {
  name        = "${var.name_prefix}-sg-alb"
  description = "ALB: HTTP/HTTPS from the internet, forwards to the k3s ingress NodePort"
  vpc_id      = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-sg-alb"
    Tier = "public"
  }
}

resource "aws_security_group" "app" {
  name        = "${var.name_prefix}-sg-app"
  description = "k3s server and agents: ingress NodePort from the ALB, cluster traffic between nodes"
  vpc_id      = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-sg-app"
    Tier = "app"
  }
}

resource "aws_security_group" "db" {
  name        = "${var.name_prefix}-sg-db"
  description = "PostgreSQL primary and replica: 5432 from the app tier and from each other only"
  vpc_id      = aws_vpc.this.id

  tags = {
    Name = "${var.name_prefix}-sg-db"
    Tier = "db"
  }
}

# ---------------------------------------------------------------------------
# ALB
# ---------------------------------------------------------------------------

#trivy:ignore:AVD-AWS-0107 -- public LB must accept the internet on 80/443
resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTP from the internet (redirected to HTTPS by the listener)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"

  tags = {
    Name = "${var.name_prefix}-sg-alb-in-http"
  }
}

#trivy:ignore:AVD-AWS-0107 -- public LB must accept the internet on 80/443
resource "aws_vpc_security_group_ingress_rule" "alb_https" {
  security_group_id = aws_security_group.alb.id
  description       = "HTTPS from the internet"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"

  tags = {
    Name = "${var.name_prefix}-sg-alb-in-https"
  }
}

resource "aws_vpc_security_group_egress_rule" "alb_to_app" {
  security_group_id            = aws_security_group.alb.id
  description                  = "Forward requests and health checks (/readyz) to the k3s ingress NodePort"
  ip_protocol                  = "tcp"
  from_port                    = var.ingress_node_port
  to_port                      = var.ingress_node_port
  referenced_security_group_id = aws_security_group.app.id

  tags = {
    Name = "${var.name_prefix}-sg-alb-out-to-app"
  }
}

# ---------------------------------------------------------------------------
# App tier (k3s nodes)
# ---------------------------------------------------------------------------

resource "aws_vpc_security_group_ingress_rule" "app_from_alb" {
  security_group_id            = aws_security_group.app.id
  description                  = "Ingress NodePort from the ALB only"
  ip_protocol                  = "tcp"
  from_port                    = var.ingress_node_port
  to_port                      = var.ingress_node_port
  referenced_security_group_id = aws_security_group.alb.id

  tags = {
    Name = "${var.name_prefix}-sg-app-in-from-alb"
  }
}

# k3s needs these ports between its own nodes (docs.k3s.io "Inbound Rules"):
#   6443/tcp  agents -> server: Kubernetes API / node registration
#   10250/tcp kubelet: metrics-server, kubectl logs/exec
#   8472/udp  flannel VXLAN: pod-to-pod traffic between nodes
resource "aws_vpc_security_group_ingress_rule" "app_k3s_api" {
  security_group_id            = aws_security_group.app.id
  description                  = "k3s API server from other cluster nodes"
  ip_protocol                  = "tcp"
  from_port                    = 6443
  to_port                      = 6443
  referenced_security_group_id = aws_security_group.app.id

  tags = {
    Name = "${var.name_prefix}-sg-app-in-k3s-api"
  }
}

resource "aws_vpc_security_group_ingress_rule" "app_kubelet" {
  security_group_id            = aws_security_group.app.id
  description                  = "kubelet API from other cluster nodes (metrics-server, logs, exec)"
  ip_protocol                  = "tcp"
  from_port                    = 10250
  to_port                      = 10250
  referenced_security_group_id = aws_security_group.app.id

  tags = {
    Name = "${var.name_prefix}-sg-app-in-kubelet"
  }
}

resource "aws_vpc_security_group_ingress_rule" "app_flannel" {
  security_group_id            = aws_security_group.app.id
  description                  = "flannel VXLAN overlay (pod network) between cluster nodes"
  ip_protocol                  = "udp"
  from_port                    = 8472
  to_port                      = 8472
  referenced_security_group_id = aws_security_group.app.id

  tags = {
    Name = "${var.name_prefix}-sg-app-in-flannel"
  }
}

# Egress of the app tier. 80/443 to the internet go through the NAT
# (packages, k3s install, ECR, SSM, Secrets Manager, CloudWatch APIs).
#trivy:ignore:AVD-AWS-0104 -- egress via NAT is required for AWS APIs and packages
resource "aws_vpc_security_group_egress_rule" "app_https" {
  security_group_id = aws_security_group.app.id
  description       = "HTTPS to AWS APIs (ECR, SSM, Secrets Manager, CloudWatch) and package repos via NAT"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"

  tags = {
    Name = "${var.name_prefix}-sg-app-out-https"
  }
}

#trivy:ignore:AVD-AWS-0104 -- OS package mirrors still use plain HTTP (signed packages)
resource "aws_vpc_security_group_egress_rule" "app_http" {
  security_group_id = aws_security_group.app.id
  description       = "HTTP to OS package mirrors via NAT (packages are GPG-signed)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"

  tags = {
    Name = "${var.name_prefix}-sg-app-out-http"
  }
}

resource "aws_vpc_security_group_egress_rule" "app_to_db" {
  security_group_id            = aws_security_group.app.id
  description                  = "App pods (SNAT to the node IP) connect to PostgreSQL"
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
  referenced_security_group_id = aws_security_group.db.id

  tags = {
    Name = "${var.name_prefix}-sg-app-out-to-db"
  }
}

resource "aws_vpc_security_group_egress_rule" "app_to_app" {
  security_group_id            = aws_security_group.app.id
  description                  = "Any traffic to other cluster nodes (filtered by their ingress rules)"
  ip_protocol                  = "-1"
  referenced_security_group_id = aws_security_group.app.id

  tags = {
    Name = "${var.name_prefix}-sg-app-out-to-app"
  }
}

# ---------------------------------------------------------------------------
# DB tier (PostgreSQL primary + replica)
# ---------------------------------------------------------------------------

resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  description                  = "PostgreSQL from the app tier (k3s nodes) only"
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
  referenced_security_group_id = aws_security_group.app.id

  tags = {
    Name = "${var.name_prefix}-sg-db-in-from-app"
  }
}

resource "aws_vpc_security_group_ingress_rule" "db_replication" {
  security_group_id            = aws_security_group.db.id
  description                  = "Streaming replication between primary and replica"
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
  referenced_security_group_id = aws_security_group.db.id

  tags = {
    Name = "${var.name_prefix}-sg-db-in-replication"
  }
}

resource "aws_vpc_security_group_egress_rule" "db_replication" {
  security_group_id            = aws_security_group.db.id
  description                  = "Replica connects to the primary for streaming replication"
  ip_protocol                  = "tcp"
  from_port                    = var.db_port
  to_port                      = var.db_port
  referenced_security_group_id = aws_security_group.db.id

  tags = {
    Name = "${var.name_prefix}-sg-db-out-replication"
  }
}

#trivy:ignore:AVD-AWS-0104 -- egress via NAT/S3 endpoint is required for backups, SSM and secrets
resource "aws_vpc_security_group_egress_rule" "db_https" {
  security_group_id = aws_security_group.db.id
  description       = "HTTPS to S3 (backups), Secrets Manager, SSM, CloudWatch via NAT / S3 endpoint"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = "0.0.0.0/0"

  tags = {
    Name = "${var.name_prefix}-sg-db-out-https"
  }
}

#trivy:ignore:AVD-AWS-0104 -- OS package mirrors still use plain HTTP (signed packages)
resource "aws_vpc_security_group_egress_rule" "db_http" {
  security_group_id = aws_security_group.db.id
  description       = "HTTP to OS package mirrors via NAT (packages are GPG-signed)"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
  cidr_ipv4         = "0.0.0.0/0"

  tags = {
    Name = "${var.name_prefix}-sg-db-out-http"
  }
}
