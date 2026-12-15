# OPA EC2 Instances Security Group

resource "aws_security_group" "first_cluster_ec2" {
  count       = local.is-development ? 1 : 0
  name        = "${local.first_cluster_name}-cluster-ec2-security-group"
  description = "Controls access to the cluster EC2 instances"
  vpc_id      = data.aws_vpc.shared[0].id

  tags = merge(local.tags,
    { Name = lower(format("%s-ec2-sg", local.first_cluster_name)) }
  )
}

# INGRESS Rules

# resource "aws_vpc_security_group_ingress_rule" "cluster_ec2_opahub_lb" {
#   security_group_id            = aws_security_group.cluster_ec2.id
#   referenced_security_group_id = aws_security_group.opahub_load_balancer.id
#   ip_protocol                  = "tcp"
#   from_port                    = 0
#   to_port                      = 65353
#   description                  = "Traffic from OPAHUB ALB to OIA EC2 instances"
# }

# resource "aws_vpc_security_group_ingress_rule" "cluster_ec2_connector_lb" {
#   security_group_id            = aws_security_group.cluster_ec2.id
#   referenced_security_group_id = aws_security_group.connector_load_balancer.id
#   ip_protocol                  = "tcp"
#   from_port                    = 0
#   to_port                      = 65353
#   description                  = "Traffic from Connector ALB to OIA EC2 instances"
# }

# resource "aws_vpc_security_group_ingress_rule" "cluster_ec2_service_adaptor_lb" {
#   security_group_id            = aws_security_group.cluster_ec2.id
#   referenced_security_group_id = aws_security_group.adaptor_load_balancer.id
#   ip_protocol                  = "tcp"
#   from_port                    = 0
#   to_port                      = 65353
#   description                  = "Traffic from Service Adaptor ALB to OIA EC2 instances"
# }


# EGRESS Rules

resource "aws_vpc_security_group_egress_rule" "first_cluster_ec2_egress_vpce" {
  for_each = local.is-development ? toset([
    data.aws_subnet.vpce_subnets_a[0].cidr_block,
    data.aws_subnet.vpce_subnets_b[0].cidr_block,
    data.aws_subnet.vpce_subnets_c[0].cidr_block,
  ]) : toset([])
  security_group_id = aws_security_group.first_cluster_ec2[0].id
  description       = "Allow egress to VPC endpoints (logs/ecs/secrets)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_egress_rule" "first_cluster_oia_ec2_egress_s3" {
  count             = local.is-development ? 1 : 0
  security_group_id = aws_security_group.first_cluster_ec2[0].id
  description       = "Allow S3 access via gateway endpoint (prefix list)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_id    = data.aws_prefix_list.s3[0].id
}

resource "aws_vpc_security_group_egress_rule" "first_cluster_ec2_egress_443" {
  for_each = local.is-development ? toset([
    data.aws_subnet.private_subnets_a[0].cidr_block,
    data.aws_subnet.private_subnets_b[0].cidr_block,
    data.aws_subnet.private_subnets_c[0].cidr_block,
  ]) : toset([])
  security_group_id = aws_security_group.first_cluster_ec2[0].id
  description       = "HTTPS"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

# resource "aws_vpc_security_group_egress_rule" "first_cluster_ec2_egress_mysql" {
#   for_each          = toset([
#     data.aws_subnet.data_subnets_a.cidr_block,
#     data.aws_subnet.data_subnets_b.cidr_block,
#     data.aws_subnet.data_subnets_c.cidr_block,
#   ])
#   security_group_id = aws_security_group.first_cluster_ec2.id
#   description       = "MySQL"
#   ip_protocol       = "tcp"
#   from_port         = 3306
#   to_port           = 3306
#   cidr_ipv4         = each.value
# }

# resource "aws_vpc_security_group_egress_rule" "first_cluster_ec2_egress_1521" {
#   for_each          = toset([
#     data.aws_subnet.data_subnets_a.cidr_block,
#     data.aws_subnet.data_subnets_b.cidr_block,
#     data.aws_subnet.data_subnets_c.cidr_block,
#   ])
#   security_group_id = aws_security_group.first_cluster_ec2.id
#   description       = "Allow egress to protected subnets"
#   ip_protocol       = "tcp"
#   from_port         = 1521
#   to_port           = 1521
#   cidr_ipv4         = each.value
# }

# resource "aws_vpc_security_group_egress_rule" "first_cluster_ec2_egress_1522" {
#   for_each          = toset([
#     data.aws_subnet.data_subnets_a.cidr_block,
#     data.aws_subnet.data_subnets_b.cidr_block,
#     data.aws_subnet.data_subnets_c.cidr_block,
#   ])
#   security_group_id = aws_security_group.first_cluster_ec2.id
#   description       = "Allow egress to protected subnets on port 1522"
#   ip_protocol       = "tcp"
#   from_port         = 1522
#   to_port           = 1522
#   cidr_ipv4         = each.value
# }

# resource "aws_vpc_security_group_egress_rule" "first_cluster_ec2_egress_2049_efs" {
#   security_group_id            = aws_security_group.first_cluster_ec2.id
#   description                  = "Allow egress to EFS security group on port 2049"
#   ip_protocol                  = "tcp"
#   from_port                    = 2049
#   to_port                      = 2049
#   referenced_security_group_id = aws_security_group.oia-efs-security-group.id
# }

# Connector and Service Adaptor EC2 Instances Security Group

resource "aws_security_group" "second_cluster_ec2" {
  count       = local.is-development ? 1 : 0
  name        = "${local.second_cluster_name}-cluster-ec2-security-group"
  description = "Controls access to the cluster EC2 instances"
  vpc_id      = data.aws_vpc.shared[0].id

  tags = merge(local.tags,
    { Name = lower(format("%s-ec2-sg", local.second_cluster_name)) }
  )
}

# INGRESS Rules

# EGRESS Rules

resource "aws_vpc_security_group_egress_rule" "second_cluster_ec2_egress_vpce" {
  for_each = local.is-development ? toset([
    data.aws_subnet.vpce_subnets_a[0].cidr_block,
    data.aws_subnet.vpce_subnets_b[0].cidr_block,
    data.aws_subnet.vpce_subnets_c[0].cidr_block,
  ]) : toset([])
  security_group_id = aws_security_group.second_cluster_ec2[0].id
  description       = "Allow egress to VPC endpoints (logs/ecs/secrets)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_egress_rule" "second_cluster_ec2_egress_s3" {
  count             = local.is-development ? 1 : 0
  security_group_id = aws_security_group.second_cluster_ec2[0].id
  description       = "Allow S3 access via gateway endpoint (prefix list)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_id    = data.aws_prefix_list.s3[0].id
}

# resource "aws_vpc_security_group_egress_rule" "second_cluster_ec2_egress_443" {
#   for_each          = toset([
#     data.aws_subnet.private_subnets_a.cidr_block,
#     data.aws_subnet.private_subnets_b.cidr_block,
#     data.aws_subnet.private_subnets_c.cidr_block,
#   ])
#   security_group_id = aws_security_group.second_cluster_ec2.id
#   description       = "HTTPS"
#   ip_protocol       = "tcp"
#   from_port         = 443
#   to_port           = 443
#   cidr_ipv4         = each.value
# }

# resource "aws_vpc_security_group_egress_rule" "second_cluster_ec2_egress_mysql" {
#   for_each          = toset([
#     data.aws_subnet.data_subnets_a.cidr_block,
#     data.aws_subnet.data_subnets_b.cidr_block,
#     data.aws_subnet.data_subnets_c.cidr_block,
#   ])
#   security_group_id = aws_security_group.second_cluster_ec2.id
#   description       = "MySQL"
#   ip_protocol       = "tcp"
#   from_port         = 3306
#   to_port           = 3306
#   cidr_ipv4         = each.value
# }

# resource "aws_vpc_security_group_egress_rule" "second_cluster_ec2_egress_1521" {
#   for_each          = toset([
#     data.aws_subnet.data_subnets_a.cidr_block,
#     data.aws_subnet.data_subnets_b.cidr_block,
#     data.aws_subnet.data_subnets_c.cidr_block,
#   ])
#   security_group_id = aws_security_group.second_cluster_ec2.id
#   description       = "Allow egress to protected subnets"
#   ip_protocol       = "tcp"
#   from_port         = 1521
#   to_port           = 1521
#   cidr_ipv4         = each.value
# }

# resource "aws_vpc_security_group_egress_rule" "second_cluster_ec2_egress_1522" {
#   for_each          = toset([
#     data.aws_subnet.data_subnets_a.cidr_block,
#     data.aws_subnet.data_subnets_b.cidr_block,
#     data.aws_subnet.data_subnets_c.cidr_block,
#   ])
#   security_group_id = aws_security_group.second_cluster_ec2.id
#   description       = "Allow egress to protected subnets on port 1522"
#   ip_protocol       = "tcp"
#   from_port         = 1522
#   to_port           = 1522
#   cidr_ipv4         = each.value
# }

# resource "aws_vpc_security_group_egress_rule" "second_cluster_ec2_egress_2049_efs" {
#   security_group_id            = aws_security_group.second_cluster_ec2.id
#   description                  = "Allow egress to EFS security group on port 2049"
#   ip_protocol                  = "tcp"
#   from_port                    = 2049
#   to_port                      = 2049
#   referenced_security_group_id = aws_security_group.oia-efs-security-group.id
# }