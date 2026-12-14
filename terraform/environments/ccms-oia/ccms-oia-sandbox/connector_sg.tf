# Connector Load Balancer Security Group

resource "aws_security_group" "connector_load_balancer" {
  count       = local.is-development ? 1 : 0
  name_prefix = "${local.connector_app_name}-load-balancer-sg"
  description = "Controls access to ${local.connector_app_name} lb"
  vpc_id      = data.aws_vpc.shared[0].id

  tags = merge(local.tags,
    { Name = lower(format("%s-lb-sg", local.connector_app_name)) }
  )
}

# HTTPS ingress from private subnets
resource "aws_vpc_security_group_ingress_rule" "connector_alb_ingress_443_a" {
  count             = local.is-development ? 1 : 0
  security_group_id = aws_security_group.connector_load_balancer[0].id
  cidr_ipv4         = data.aws_subnet.private_subnets_a[0].cidr_block
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  description       = "HTTPS from private subnet A"
}

resource "aws_vpc_security_group_ingress_rule" "connector_alb_ingress_443_b" {
  count             = local.is-development ? 1 : 0
  security_group_id = aws_security_group.connector_load_balancer[0].id
  cidr_ipv4         = data.aws_subnet.private_subnets_b[0].cidr_block
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  description       = "HTTPS from private subnet B"
}

resource "aws_vpc_security_group_ingress_rule" "connector_alb_ingress_443_c" {
  count             = local.is-development ? 1 : 0
  security_group_id = aws_security_group.connector_load_balancer[0].id
  cidr_ipv4         = data.aws_subnet.private_subnets_c[0].cidr_block
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  description       = "HTTPS from private subnet C"
}

resource "aws_vpc_security_group_ingress_rule" "connector_alb_ingress_workspace" {
  count             = local.is-development ? 1 : 0
  security_group_id = aws_security_group.connector_load_balancer[0].id
  cidr_ipv4         = local.application_data.accounts[local.environment].aws_workspace
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  description       = "AWS Workspace"
}

# Allow all outbound (to be restricted later)
resource "aws_vpc_security_group_egress_rule" "connector_alb_egress_ecs_tasks" {
  count                        = local.is-development ? 1 : 0
  security_group_id            = aws_security_group.connector_load_balancer[0].id
  ip_protocol                  = "tcp"
  description                  = "Allow all outbound traffic (to be locked down later)"
  from_port                    = local.application_data.accounts[local.environment].connector_server_port
  to_port                      = local.application_data.accounts[local.environment].connector_server_port
  referenced_security_group_id = aws_security_group.ecs_tasks_connector[0].id
}

# Container Security Group

resource "aws_security_group" "ecs_tasks_connector" {
  count       = local.is-development ? 1 : 0
  name_prefix = "${local.connector_app_name}-ecs-tasks-security-group"
  description = "Controls access to ${local.connector_app_name} containers"
  vpc_id      = data.aws_vpc.shared[0].id

  tags = merge(local.tags,
    { Name = lower(format("%s-task-sg", local.connector_app_name)) }
  )
}

# Ingress from Connector ALB to ECS containers
# resource "aws_vpc_security_group_ingress_rule" "ecs_tasks_connector_ingress_ec2" {
#   security_group_id            = aws_security_group.ecs_tasks_connector.id
#   referenced_security_group_id = aws_security_group.cluster_ec2.id
#   ip_protocol                  = "tcp"
#   from_port                    = local.application_data.accounts[local.environment].connector_server_port
#   to_port                      = local.application_data.accounts[local.environment].connector_server_port
#   description                  = "Allow ALB to reach Connector container port"
# }

# Ingress from Connector ALB to ECS containers
resource "aws_vpc_security_group_ingress_rule" "ecs_tasks_connector_ingress_ec2" {
  count                        = local.is-development ? 1 : 0
  security_group_id            = aws_security_group.ecs_tasks_connector[0].id
  referenced_security_group_id = aws_security_group.connector_load_balancer[0].id
  ip_protocol                  = "tcp"
  from_port                    = local.application_data.accounts[local.environment].connector_server_port
  to_port                      = local.application_data.accounts[local.environment].connector_server_port
  description                  = "Allow ALB to reach Connector container port"
}
# All outbound traffic from ECS containers
# resource "aws_vpc_security_group_egress_rule" "ecs_tasks_connector_egress_all" {
#   security_group_id = aws_security_group.ecs_tasks_connector.id
#   cidr_ipv4         = "0.0.0.0/0"
#   ip_protocol       = "-1"
#   description       = "Allow all outbound traffic"
# }

resource "aws_vpc_security_group_egress_rule" "ecs_tasks_connector_egress_vpce" {
  for_each = local.is-development ? toset([
    data.aws_subnet.vpce_subnets_a[0].cidr_block,
    data.aws_subnet.vpce_subnets_b[0].cidr_block,
    data.aws_subnet.vpce_subnets_c[0].cidr_block,
  ]) : toset([])
  security_group_id = aws_security_group.ecs_tasks_connector[0].id
  description       = "Allow egress to VPC endpoints (logs/ecs/secrets)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_egress_rule" "ecs_tasks_connector_egress_s3" {
  count             = local.is-development ? 1 : 0
  security_group_id = aws_security_group.ecs_tasks_connector[0].id
  description       = "Allow S3 access via gateway endpoint (prefix list)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_id    = data.aws_prefix_list.s3[0].id
}

resource "aws_vpc_security_group_egress_rule" "ecs_tasks_connector_egress_443" {
  for_each = local.is-development ? toset([
    data.aws_subnet.private_subnets_a[0].cidr_block,
    data.aws_subnet.private_subnets_b[0].cidr_block,
    data.aws_subnet.private_subnets_c[0].cidr_block
  ]) : toset([])
  security_group_id = aws_security_group.ecs_tasks_connector[0].id
  description       = "HTTPS"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_egress_rule" "ecs_tasks_connector_egress_1521" {
  for_each = local.is-development ? toset([
    data.aws_subnet.data_subnets_a[0].cidr_block,
    data.aws_subnet.data_subnets_b[0].cidr_block,
    data.aws_subnet.data_subnets_c[0].cidr_block,
  ]) : toset([])
  security_group_id = aws_security_group.ecs_tasks_connector[0].id
  description       = "Allow egress to protected subnets"
  ip_protocol       = "tcp"
  from_port         = 1521
  to_port           = 1521
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_egress_rule" "ecs_tasks_connector_egress_1522" {
  for_each = local.is-development ? toset([
    data.aws_subnet.data_subnets_a[0].cidr_block,
    data.aws_subnet.data_subnets_b[0].cidr_block,
    data.aws_subnet.data_subnets_c[0].cidr_block,
  ]) : toset([])
  security_group_id = aws_security_group.ecs_tasks_connector[0].id
  description       = "Allow egress to protected subnets on port 1522"
  ip_protocol       = "tcp"
  from_port         = 1522
  to_port           = 1522
  cidr_ipv4         = each.value
}

# resource "aws_vpc_security_group_egress_rule" "ecs_tasks_connector_egress_2049_efs" {
#   security_group_id            = aws_security_group.ecs_tasks_connector.id
#   description                  = "Allow egress to EFS security group on port 2049"
#   ip_protocol                  = "tcp"
#   from_port                    = 2049
#   to_port                      = 2049
#   referenced_security_group_id = aws_security_group.oia-efs-security-group.id
# }