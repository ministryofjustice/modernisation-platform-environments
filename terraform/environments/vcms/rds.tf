resource "aws_db_instance" "mariadb" {
  identifier             = "vcms-${local.environment}"
  snapshot_identifier    = local.app_config.db_snapshot_identifier
  allocated_storage      = local.app_config.db_allocated_storage
  db_name                = local.app_config.db_name
  engine                 = "mariadb"
  engine_version         = local.app_config.db_engine_version
  instance_class         = local.app_config.db_instance_class
  username               = local.app_config.db_root_user
  password               = random_id.db_password.b64_url
  parameter_group_name   = aws_db_parameter_group.vcms.name
  db_subnet_group_name   = aws_db_subnet_group.mariadb.name
  vpc_security_group_ids = [aws_security_group.mariadb.id]
  skip_final_snapshot    = true
  storage_encrypted      = true

  apply_immediately = local.app_config.db_apply_immediately

  lifecycle {
    prevent_destroy = true
  }
}

resource "random_id" "db_password" {
  byte_length = 16
}

resource "aws_ssm_parameter" "db_password" {
  name        = "${local.app_config.db_name}-db-root-password"
  description = "The parameter description"
  type        = "SecureString"
  value       = random_id.db_password.b64_url
  tags        = local.tags
  overwrite   = true
}

resource "aws_db_parameter_group" "vcms" {
  name   = "${local.app_config.db_name}-${join("-", slice(split(".", local.app_config.db_engine_version), 0, 2))}"
  family = "mariadb${join(".", slice(split(".", local.app_config.db_engine_version), 0, 2))}"

  # TODO: Review engine version
  dynamic "parameter" {
    for_each = startswith(local.app_config.db_engine_version, "10.11") ? {
      general_log = "1"
      log_output  = "TABLE"
      } : startswith(local.app_config.db_engine_version, "10.5") ? {
      slow_query_log = "1"
      general_log    = "1"
      log_output     = "FILE"
    } : {}

    content {
      name  = parameter.key
      value = parameter.value

      apply_method = parameter.key == "log_output" && startswith(local.app_config.db_engine_version, "10.11") ? "pending-reboot" : null
    }
  }

  tags = local.tags
}

resource "aws_db_subnet_group" "mariadb" {
  name       = "mariadb-subnet-group"
  subnet_ids = local.account_config.private_subnet_ids

  tags = local.tags
}

resource "aws_security_group" "mariadb" {
  name        = "rds-mariadb-sg"
  description = "SG for mariadb"
  vpc_id      = local.account_info.vpc_id

  ingress {
    description     = "MySQL from ECS tasks"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.ecs_service.id]
  }

  ingress {
    description     = "Allow incoming traffic from the bastion to RDS"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [module.bastion_linux.bastion_security_group]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }

  tags = local.tags
}
