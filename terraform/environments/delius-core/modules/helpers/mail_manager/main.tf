resource "aws_mailmanager_ingress_point" "pwm" {
  name = "${var.env_name}-pwm"
  type = "AUTH"

  traffic_policy_id = aws_mailmanager_traffic_policy.pwm.id
  rule_set_id       = aws_mailmanager_rule_set.pwm.id
  tls_policy        = "REQUIRED"

  network_configuration {
    private_network_configuration {
      vpc_endpoint_id = aws_vpc_endpoint.pwm_mail_manager.id
    }
  }

  ingress_point_configuration {
    secret_arn = aws_secretsmanager_secret.pwm_mail_manager_auth.arn
  }

  depends_on = [
    aws_secretsmanager_secret_version.pwm_mail_manager_auth,
    aws_secretsmanager_secret_policy.pwm_mail_manager_auth,
    aws_kms_key.pwm_mail_manager
  ]
}

resource "aws_mailmanager_traffic_policy" "pwm" {
  name                   = "${var.env_name}-pwm"
  default_action         = "DENY"
  max_message_size_bytes = 10485760
}

resource "random_password" "pwm_smtp" {
  length           = 32
  special          = true
  override_special = "?]_[!-}"

  min_lower   = 1
  min_upper   = 1
  min_numeric = 1
  min_special = 1
}

resource "aws_secretsmanager_secret" "pwm_mail_manager_auth" {
  name       = "/${var.env_name}/pwm/mail-manager-auth"
  kms_key_id = aws_kms_key.pwm_mail_manager.arn
}

resource "aws_secretsmanager_secret_version" "pwm_mail_manager_auth" {
  secret_id = aws_secretsmanager_secret.pwm_mail_manager_auth.id

  secret_string_wo = jsonencode({
    password = random_password.pwm_smtp.result
  })

  secret_string_wo_version = 1
}

resource "aws_secretsmanager_secret_policy" "pwm_mail_manager_auth" {
  secret_arn = aws_secretsmanager_secret.pwm_mail_manager_auth.arn

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ses.amazonaws.com"
        }
        Action   = "secretsmanager:GetSecretValue"
        Resource = aws_secretsmanager_secret.pwm_mail_manager_auth.arn

        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
          ArnLike = {
            "aws:SourceArn" = "arn:aws:ses:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:mailmanager-ingress-point/*"
          }
        }
      }
    ]
  })
}

resource "aws_kms_key" "pwm_mail_manager" {
  description             = "KMS key for PWM Mail Manager authentication"
  enable_key_rotation     = true
  deletion_window_in_days = 30

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "EnableAccountAdministration"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "AllowSESToDecrypt"
        Effect = "Allow"
        Principal = {
          Service = "ses.amazonaws.com"
        }
        Action   = "kms:Decrypt"
        Resource = "*"
        Condition = {
          StringEquals = {
            "kms:ViaService"    = "secretsmanager.${data.aws_region.current.region}.amazonaws.com"
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
          ArnLike = {
            "aws:SourceArn" = "arn:aws:ses:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:mailmanager-ingress-point/*"
          }
        }
      }
    ]
  })
}

resource "aws_secretsmanager_secret" "pwm_smtp" {
  name = "/${var.env_name}/pwm/ses-smtp"
}

resource "aws_secretsmanager_secret_version" "pwm_smtp" {
  secret_id = aws_secretsmanager_secret.pwm_smtp.id

  secret_string_wo = jsonencode({
    ses_smtp_user     = aws_mailmanager_ingress_point.pwm.id
    ses_smtp_password = random_password.pwm_smtp.result
  })

  secret_string_wo_version = 1
}

resource "aws_iam_role" "pwm_mail_manager" {
  name = "${var.env_name}-pwm-mail-manager"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "ses.amazonaws.com"
        }
        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy" "pwm_mail_manager" {
  name = "${var.env_name}-pwm-mail-manager-send"
  role = aws_iam_role.pwm_mail_manager.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "ses:SendRawEmail"
        Resource = var.ses_domain_identity_arn
      }
    ]
  })
}

resource "aws_mailmanager_rule_set" "pwm" {
  name = "${var.env_name}-pwm"

  rule {
    name = "send-to-internet"

    action {
      send {
        role_arn              = aws_iam_role.pwm_mail_manager.arn
        action_failure_policy = "DROP"
      }
    }
  }
}

resource "aws_security_group" "pwm_mail_manager_vpce" {
  name        = "${var.env_name}-pwm-mail-manager-vpce"
  description = "Allow SMTP access to Mail Manager from PWM only"
  vpc_id      = var.vpc_id

  ingress {
    description     = "SMTP from PWM ECS tasks"
    protocol        = "tcp"
    from_port       = 587
    to_port         = 587
    security_groups = [var.pwm_sg_id]
  }
}

resource "aws_vpc_endpoint" "pwm_mail_manager" {
  vpc_id              = var.vpc_id
  vpc_endpoint_type   = "Interface"
  service_name        = "com.amazonaws.${data.aws_region.current.region}.mail-manager-smtp.auth"
  subnet_ids          = var.subnet_ids
  security_group_ids  = [aws_security_group.pwm_mail_manager_vpce.id]
  private_dns_enabled = false
}