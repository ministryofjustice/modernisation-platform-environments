# Security Group for EBSAPPS
resource "aws_security_group" "ec2_sg_ebsapps" {
  name        = "ec2_sg_ebsapps"
  description = "SG traffic control for EBSAPPS"
  vpc_id      = data.aws_vpc.shared.id
  tags = merge(local.tags,
    { Name = lower(format("sg-%s-%s-ebsapps", local.application_name, local.environment)) }
  )
}

# INGRESS Rules

### HTTPS

resource "aws_security_group_rule" "ingress_traffic_ebsapps_443" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "ingress"
  description       = "HTTPS"
  protocol          = "TCP"
  from_port         = 443
  to_port           = 443
  cidr_blocks       = [data.aws_vpc.shared.cidr_block]
}

### SSH

resource "aws_security_group_rule" "ingress_traffic_ebsapps_22" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "ingress"
  description       = "SSH"
  protocol          = "TCP"
  from_port         = 22
  to_port           = 22
  cidr_blocks       = [data.aws_vpc.shared.cidr_block]
}

### Oracle Listerner Port

resource "aws_security_group_rule" "ingress_traffic_ebsapps_152x" {
  security_group_id        = aws_security_group.ec2_sg_ebsapps.id
  type                     = "ingress"
  description              = "Oracle Net Listener"
  protocol                 = "TCP"
  from_port                = 1521
  to_port                  = 1522
  source_security_group_id = aws_security_group.ec2_sg_ebsdb.id
}

### Oracle LDAP SSL

resource "aws_security_group_rule" "ingress_traffic_ebsapps_1636" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "ingress"
  description       = "Oracle LDAP SSL"
  protocol          = "TCP"
  from_port         = 1636
  to_port           = 1636
  cidr_blocks       = [data.aws_vpc.shared.cidr_block]
}

### Oracle HTTP

resource "aws_security_group_rule" "ingress_traffic_ebsapps_800x" {
  security_group_id        = aws_security_group.ec2_sg_ebsapps.id
  type                     = "ingress"
  description              = "Oracle HTTP"
  protocol                 = "TCP"
  from_port                = 8000
  to_port                  = 8005
  source_security_group_id = aws_security_group.sg_ebsapps_internal_alb.id
}

### Oracle HTTPS

resource "aws_security_group_rule" "ingress_traffic_ebsapps_4443" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "ingress"
  description       = "Oracle HTTPS"
  protocol          = "TCP"
  from_port         = 4443
  to_port           = 4444
  cidr_blocks       = [data.aws_vpc.shared.cidr_block]
}

# EGRESS Rules

### HTTP

resource "aws_security_group_rule" "egress_traffic_ebsapps_80" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "egress"
  description       = "Oracle HTTPs"
  protocol          = "TCP"
  from_port         = 80
  to_port           = 80
  cidr_blocks       = [data.aws_vpc.shared.cidr_block]
}

### HTTPS

resource "aws_security_group_rule" "egress_traffic_ebsapps_443" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "egress"
  description       = "HTTPS"
  protocol          = "TCP"
  from_port         = 443
  to_port           = 443
  cidr_blocks       = [data.aws_vpc.shared.cidr_block]
}



### SSH

resource "aws_security_group_rule" "egress_traffic_ebsapps_22" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "egress"
  description       = "SSH"
  protocol          = "TCP"
  from_port         = 22
  to_port           = 22
  cidr_blocks       = [data.aws_vpc.shared.cidr_block]
}



### ORACLE Net Listener

resource "aws_security_group_rule" "egress_traffic_ebsapps_152x" {
  security_group_id        = aws_security_group.ec2_sg_ebsapps.id
  type                     = "egress"
  description              = "ORACLE Net Listener"
  protocol                 = "TCP"
  from_port                = 1521
  to_port                  = 1522
  source_security_group_id = aws_security_group.ec2_sg_ebsdb.id
}




### Oracle LDAP SSL

resource "aws_security_group_rule" "egress_traffic_ebsapps_1636" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "egress"
  description       = "Oracle LDAP SSL"
  protocol          = "TCP"
  from_port         = 1636
  to_port           = 1636
  cidr_blocks       = [data.aws_vpc.shared.cidr_block]
}

resource "aws_security_group_rule" "egress_traffic_ebsapps_1636_ebsdb" {
  security_group_id        = aws_security_group.ec2_sg_ebsapps.id
  type                     = "egress"
  description              = "Oracle LDAP SSL to EBS database"
  protocol                 = "TCP"
  from_port                = 1636
  to_port                  = 1636
  source_security_group_id = aws_security_group.ec2_sg_ebsdb.id
}



### Lloyds FTP

resource "aws_security_group_rule" "egress_traffic_ebsapps_50000" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "egress"
  description       = "Oracle"
  protocol          = "TCP"
  from_port         = 50000
  to_port           = 51000
  cidr_blocks       = ["0.0.0.0/0"]
}

### Oracle HTTP

resource "aws_security_group_rule" "egress_traffic_ebsapps_800x" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "egress"
  description       = "Oracle HTTP"
  protocol          = "TCP"
  from_port         = 8000
  to_port           = 8005
  cidr_blocks       = [data.aws_vpc.shared.cidr_block]
}

### Oracle HTTPS

resource "aws_security_group_rule" "egress_traffic_ebsapps_4443" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "egress"
  description       = "Oracle HTTPS"
  protocol          = "TCP"
  from_port         = 4443
  to_port           = 4444
  cidr_blocks       = [data.aws_vpc.shared.cidr_block]
}

resource "aws_vpc_security_group_egress_rule" "egress_ebsapps_vpce" {
  for_each = toset([
    data.aws_subnet.vpce_subnets_a.cidr_block,
    data.aws_subnet.vpce_subnets_b.cidr_block,
    data.aws_subnet.vpce_subnets_c.cidr_block,
  ])
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  description       = "Allow egress to VPC endpoints (S3 / Secrets Manager)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  cidr_ipv4         = each.value
}

resource "aws_vpc_security_group_egress_rule" "egress_ebsapps_s3" {
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  description       = "Allow S3 access via gateway endpoint (prefix list)"
  ip_protocol       = "tcp"
  from_port         = 443
  to_port           = 443
  prefix_list_id    = data.aws_prefix_list.s3.id
}

### OEM Agent Port (EBS Apps -> OMS)

resource "aws_security_group_rule" "egress_traffic_ebsapps_oem_agent_3872" {
  count             = local.environment == "development" ? 1 : 0
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "egress"
  description       = "EBS Apps to OEM OMS agent port"
  protocol          = "TCP"
  from_port         = tonumber(local.application_data.accounts[local.environment].oem.agent_port)
  to_port           = tonumber(local.application_data.accounts[local.environment].oem.agent_port)
  cidr_blocks       = [local.application_data.accounts[local.environment].oem.oms_platform_cidr]
}

### OEM OMS Upload Port (EBS Apps -> OMS)

resource "aws_security_group_rule" "egress_traffic_ebsapps_oem_oms_4903" {
  count             = local.environment == "development" ? 1 : 0
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "egress"
  description       = "EBS Apps to OEM OMS upload port"
  protocol          = "TCP"
  from_port         = tonumber(local.application_data.accounts[local.environment].oem.oms_port)
  to_port           = tonumber(local.application_data.accounts[local.environment].oem.oms_port)
  cidr_blocks       = [local.application_data.accounts[local.environment].oem.oms_platform_cidr]
}

### OEM Agent HTTPS Port (EBS Apps -> OMS)

resource "aws_security_group_rule" "egress_traffic_ebsapps_oem_https_7803" {
  count             = local.environment == "development" ? 1 : 0
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "egress"
  description       = "EBS Apps to OEM OMS agent HTTPS port"
  protocol          = "TCP"
  from_port         = 7803
  to_port           = 7803
  cidr_blocks       = [local.application_data.accounts[local.environment].oem.oms_platform_cidr]
}

### OEM DB Oracle Listener (EBS Apps -> OEM DB)

resource "aws_security_group_rule" "egress_traffic_ebsapps_oem_db_1521" {
  count             = local.environment == "development" ? 1 : 0
  security_group_id = aws_security_group.ec2_sg_ebsapps.id
  type              = "egress"
  description       = "EBS Apps to OEM DB Oracle listener"
  protocol          = "TCP"
  from_port         = 1521
  to_port           = 1521
  cidr_blocks       = [local.application_data.accounts[local.environment].oem.oem_db_platform_cidr]
}
