# Least-privilege security groups. Only 80/443 on the k3s server are open to
# the internet. No SSH anywhere: shell access goes through SSM Session Manager.

resource "aws_security_group" "server" {
  name        = "${var.prefix}-server-sg"
  description = "k3s server: ingress 80/443 from the internet, k3s API from admin IP"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.prefix}-server-sg" }
}

resource "aws_security_group" "agent" {
  name        = "${var.prefix}-agent-sg"
  description = "k3s agent: only cluster traffic"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.prefix}-agent-sg" }
}

resource "aws_security_group" "db" {
  name        = "${var.prefix}-db-sg"
  description = "MySQL VM: 3306 and exporters only from cluster nodes"
  vpc_id      = aws_vpc.main.id
  tags        = { Name = "${var.prefix}-db-sg" }
}

# --- k3s server ---
resource "aws_vpc_security_group_ingress_rule" "server_http" {
  security_group_id = aws_security_group.server.id
  description       = "HTTP to Traefik ingress"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_ingress_rule" "server_https" {
  security_group_id = aws_security_group.server.id
  description       = "HTTPS to Traefik ingress"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_ingress_rule" "server_api_admin" {
  security_group_id = aws_security_group.server.id
  description       = "k3s API from the admin IP only"
  cidr_ipv4         = var.admin_cidr
  ip_protocol       = "tcp"
  from_port         = 6443
  to_port           = 6443
}

# cluster traffic between the two nodes (API, kubelet, flannel VXLAN, metrics)
resource "aws_vpc_security_group_ingress_rule" "server_from_agent" {
  security_group_id            = aws_security_group.server.id
  description                  = "all traffic from the k3s agent"
  referenced_security_group_id = aws_security_group.agent.id
  ip_protocol                  = "-1"
}

resource "aws_vpc_security_group_ingress_rule" "agent_from_server" {
  security_group_id            = aws_security_group.agent.id
  description                  = "all traffic from the k3s server"
  referenced_security_group_id = aws_security_group.server.id
  ip_protocol                  = "-1"
}

# --- MySQL VM: only from the two node security groups ---
resource "aws_vpc_security_group_ingress_rule" "db_mysql" {
  for_each                     = { server = aws_security_group.server.id, agent = aws_security_group.agent.id }
  security_group_id            = aws_security_group.db.id
  description                  = "MySQL from k3s ${each.key}"
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 3306
  to_port                      = 3306
}

resource "aws_vpc_security_group_ingress_rule" "db_exporters" {
  for_each                     = { server = aws_security_group.server.id, agent = aws_security_group.agent.id }
  security_group_id            = aws_security_group.db.id
  description                  = "node_exporter 9100 and mysqld_exporter 9104 for Prometheus from k3s ${each.key}"
  referenced_security_group_id = each.value
  ip_protocol                  = "tcp"
  from_port                    = 9100
  to_port                      = 9104
}

# --- egress: HTTPS/HTTP out (packages, ECR, S3, SSM, CloudWatch; through NAT
# for private subnets) and anything inside the VPC (cluster, DNS, MySQL) ---
locals {
  egress_sgs = { server = aws_security_group.server.id, agent = aws_security_group.agent.id, db = aws_security_group.db.id }
}

resource "aws_vpc_security_group_egress_rule" "https" {
  for_each          = local.egress_sgs
  security_group_id = each.value
  description       = "HTTPS out: AWS APIs, ECR, package and release downloads"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
}

resource "aws_vpc_security_group_egress_rule" "http" {
  for_each          = local.egress_sgs
  security_group_id = each.value
  description       = "HTTP out: OS package mirrors"
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "tcp"
  from_port         = 80
  to_port           = 80
}

resource "aws_vpc_security_group_egress_rule" "vpc" {
  for_each          = local.egress_sgs
  security_group_id = each.value
  description       = "anything inside the VPC: cluster traffic, DNS resolver, MySQL"
  cidr_ipv4         = var.vpc_cidr
  ip_protocol       = "-1"
}

# Network ACL on the DB subnets as a second layer: 3306 only from the VPC
resource "aws_network_acl" "db" {
  vpc_id     = aws_vpc.main.id
  subnet_ids = aws_subnet.db[*].id

  ingress {
    rule_no    = 100
    action     = "allow"
    protocol   = "tcp"
    cidr_block = var.vpc_cidr
    from_port  = 0
    to_port    = 65535
  }
  # return traffic for outbound connections (dnf, S3, SSM)
  ingress {
    rule_no    = 110
    action     = "allow"
    protocol   = "tcp"
    cidr_block = "0.0.0.0/0"
    from_port  = 1024
    to_port    = 65535
  }
  ingress {
    rule_no    = 120
    action     = "allow"
    protocol   = "udp"
    cidr_block = "0.0.0.0/0"
    from_port  = 1024
    to_port    = 65535
  }
  egress {
    rule_no    = 100
    action     = "allow"
    protocol   = "-1"
    cidr_block = "0.0.0.0/0"
    from_port  = 0
    to_port    = 0
  }
  tags = { Name = "${var.prefix}-db-nacl" }
}
