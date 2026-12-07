# Security Group for ClamAV Server
resource "aws_security_group" "ec2_sg_clamav" {
  name        = "ec2_sg_clamav"
  description = "Security Group for ClamAV Server"
  vpc_id      = data.aws_vpc.shared.id
  tags = merge(local.tags,
    { Name = lower(format("sg-%s-%s-ClamAV", local.application_name, local.environment)) }
  )
}

# INGRESS Rules

### ClamAV

resource "aws_security_group_rule" "ingress_traffic_clamav_3310" {
  security_group_id        = aws_security_group.ec2_sg_clamav.id
  type                     = "ingress"
  description              = "ClamAV"
  protocol                 = "TCP"
  from_port                = 3310
  to_port                  = 3310
  source_security_group_id = aws_security_group.ec2_sg_ebsdb.id
}

### SSH

resource "aws_security_group_rule" "ingress_traffic_clamav_22" {
  security_group_id        = aws_security_group.ec2_sg_clamav.id
  type                     = "ingress"
  description              = "SSH"
  protocol                 = "TCP"
  from_port                = 22
  to_port                  = 22
  source_security_group_id = aws_security_group.ec2_sg_ebsdb.id
}



# EGRESS Rules

### HTTPS

resource "aws_security_group_rule" "egress_traffic_clamav_443" {
  security_group_id = aws_security_group.ec2_sg_clamav.id
  type              = "egress"
  description       = "HTTPS"
  protocol          = "TCP"
  from_port         = 443
  to_port           = 443
  cidr_blocks       = ["0.0.0.0/0"]
}
