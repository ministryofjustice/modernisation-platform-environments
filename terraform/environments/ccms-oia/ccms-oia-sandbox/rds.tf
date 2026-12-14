#######################################
# RDS MySQL Instance for OPAHUB
#######################################

resource "aws_db_subnet_group" "opahub_db_subnets" {
  count = local.is-development ? 1 : 0
  name  = "${local.opa_app_name}-db-subnet-group"
  subnet_ids = [
    data.aws_subnet.data_subnets_a[0].id,
    data.aws_subnet.data_subnets_b[0].id,
    data.aws_subnet.data_subnets_c[0].id
  ]

  tags = merge(local.tags, {
    Name = "${local.opa_app_name}-db-subnet-group"
  })
}

resource "aws_db_instance" "opahub_db" {
  count                       = local.is-development ? 1 : 0
  identifier                  = "${local.opa_app_name}-db"
  engine                      = "mysql"
  engine_version              = local.application_data.accounts[local.environment].db_instance_version
  instance_class              = local.application_data.accounts[local.environment].db_instance_type
  allocated_storage           = local.application_data.accounts[local.environment].db_storage_gb
  storage_type                = "gp3"
  storage_encrypted           = true
  deletion_protection         = local.application_data.accounts[local.environment].db_deletion_protection
  allow_major_version_upgrade = true
  multi_az                    = true
  username                    = jsondecode(data.aws_secretsmanager_secret_version.opahub_secrets[0].secret_string)["db_user"]
  password                    = jsondecode(data.aws_secretsmanager_secret_version.opahub_secrets[0].secret_string)["db_password"]
  port                        = 3306
  apply_immediately           = false #Toggle to true if you want changes to be applied immediately

  vpc_security_group_ids  = [aws_security_group.opahub_db[0].id]
  db_subnet_group_name    = aws_db_subnet_group.opahub_db_subnets[0].id
  option_group_name       = lookup(local.application_data.accounts[local.environment], "option_group_name", null)
  backup_retention_period = 30
  #  snapshot_identifier     = local.is-development ? local.application_data.accounts[local.environment].db_snapshot_identifier : null
  snapshot_identifier  = null
  maintenance_window   = local.application_data.accounts[local.environment].maintenance_window
  backup_window        = "03:00-06:00"
  parameter_group_name = aws_db_parameter_group.opahub_db_parameter_group[0].name

  tags = merge(local.tags, {
    Name = "${local.opa_app_name}-db"
  })
  # lifecycle {
  #   ignore_changes = [
  #      username
  #    ]
  #  }
}

resource "aws_db_parameter_group" "opahub_db_parameter_group" {
  count       = local.is-development ? 1 : 0
  name        = "${local.opa_app_name}-db-parameter-group"
  family      = "mysql8.4"
  description = "Parameter group for OPAHUB MySQL RDS instance"

  parameter {
    name  = "require_secure_transport"
    value = "1"
  }

  tags = merge(local.tags, {
    Name = "${local.opa_app_name}-db-parameter-group"
  })
}
