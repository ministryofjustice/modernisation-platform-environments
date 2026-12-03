resource "aws_security_group" "ebsapps_efs" {
  name        = "${local.component_name}-${local.env_label}-efs-sg"
  description = "Controls access to the EFS mount targets for the shared /u01 and /stage filesystems"
  vpc_id      = data.aws_vpc.shared.id

  tags = merge(local.tags, {
    Name = "${local.component_name}-${local.env_label}-efs-sg"
  })
}

resource "aws_vpc_security_group_ingress_rule" "efs_from_apps" {
  security_group_id            = aws_security_group.ebsapps_efs.id
  description                  = "EFS from EBS apps tier"
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
  referenced_security_group_id = aws_security_group.ebsapps.id
}

resource "aws_vpc_security_group_ingress_rule" "efs_from_db" {
  security_group_id            = aws_security_group.ebsapps_efs.id
  description                  = "EFS from EBS db tier (/stage)"
  ip_protocol                  = "tcp"
  from_port                    = 2049
  to_port                      = 2049
  referenced_security_group_id = aws_security_group.ebsdb.id
}

# TEMPORARY: lets the ccms-feasibility/ccms-ebs-fin ebsapps-2 instance mount these filesystems read-only to rsync
# /u01 and /stage across for the migration. Remove after the final cutover sync.
resource "aws_vpc_security_group_ingress_rule" "efs_from_feasibility_ebsapps2_migration" {
  security_group_id = aws_security_group.ebsapps_efs.id
  description       = "TEMP EFS from ccms-feasibility ebsapps-2 (migration rsync)"
  ip_protocol       = "tcp"
  from_port         = 2049
  to_port           = 2049
  cidr_ipv4         = "10.26.57.38/32"
}
