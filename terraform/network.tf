# We use the default VPC of your AWS account, to keep things simple.
# (A real company would build its own VPC with private subnets.)

data "aws_vpc" "default" {
  default = true
}

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

# ---------------------------------------------------------------- security groups
# A security group is a firewall. Nothing is open unless a rule below opens it.

resource "aws_security_group" "alb" {
  name        = "${var.project}-alb"
  description = "Load balancer: the website is open to everybody on port 80"
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_security_group" "k8s" {
  name        = "${var.project}-k8s"
  description = "Kubernetes server (the store, Prometheus, Grafana and the GitHub runner)"
  vpc_id      = data.aws_vpc.default.id
}

resource "aws_security_group" "rds" {
  name        = "${var.project}-rds"
  description = "Database: only the Kubernetes server can connect"
  vpc_id      = data.aws_vpc.default.id
}

# ---- load balancer
resource "aws_vpc_security_group_ingress_rule" "alb_http" {
  security_group_id = aws_security_group.alb.id
  description       = "Website"
  cidr_ipv4         = "0.0.0.0/0"
  from_port         = 80
  to_port           = 80
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "alb_all" {
  security_group_id = aws_security_group.alb.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# ---- kubernetes server
resource "aws_vpc_security_group_ingress_rule" "k8s_ssh" {
  security_group_id = aws_security_group.k8s.id
  description       = "SSH from my computer"
  cidr_ipv4         = var.my_ip_cidr
  from_port         = 22
  to_port           = 22
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "k8s_api_me" {
  security_group_id = aws_security_group.k8s.id
  description       = "kubectl from my computer"
  cidr_ipv4         = var.my_ip_cidr
  from_port         = 6443
  to_port           = 6443
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "k8s_web_alb" {
  security_group_id            = aws_security_group.k8s.id
  description                  = "Website from the load balancer (NodePort of the frontend)"
  referenced_security_group_id = aws_security_group.alb.id
  from_port                    = 30080
  to_port                      = 30080
  ip_protocol                  = "tcp"
}

resource "aws_vpc_security_group_ingress_rule" "k8s_grafana" {
  security_group_id = aws_security_group.k8s.id
  description       = "Grafana from my computer"
  cidr_ipv4         = var.my_ip_cidr
  from_port         = 30300
  to_port           = 30300
  ip_protocol       = "tcp"
}

resource "aws_vpc_security_group_egress_rule" "k8s_all" {
  security_group_id = aws_security_group.k8s.id
  cidr_ipv4         = "0.0.0.0/0"
  ip_protocol       = "-1"
}

# ---- database
resource "aws_vpc_security_group_ingress_rule" "rds_postgres" {
  security_group_id            = aws_security_group.rds.id
  description                  = "PostgreSQL from the Kubernetes server"
  referenced_security_group_id = aws_security_group.k8s.id
  from_port                    = 5432
  to_port                      = 5432
  ip_protocol                  = "tcp"
}
