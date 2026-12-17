module "pwm" {
  source = "../helpers/delius_microservice"

  name                  = "pwd-manager"
  certificate_arn       = local.certificate_arn
  alb_security_group_id = aws_security_group.ancillary_alb_security_group.id
  env_name              = var.env_name
  container_port_config = [
    {
      containerPort = var.delius_microservice_configs.pwm.container_port
      protocol      = "tcp"
    }
  ]

  ecs_cluster_arn = module.ecs.ecs_cluster_arn

  db_ingress_security_groups = []

  cluster_security_group_id = aws_security_group.cluster.id

  bastion_sg_id = module.bastion_linux.bastion_security_group

  ecs_service_ingress_security_group_ids = []
  ecs_service_egress_security_group_ids = [
    {
      ip_protocol = "tcp"
      port        = 389
      cidr_ipv4   = var.account_config.shared_vpc_cidr
    },
    {
      ip_protocol = "tcp"
      port        = 25
      cidr_ipv4   = "10.180.104.0/22" # https://github.com/ministryofjustice/staff-infrastructure-network-services/blob/main/README.md#smtp-relay-service

    },
    {
      ip_protocol                  = "tcp"
      port                         = 587
      referenced_security_group_id = aws_security_group.pwm_mail_manager_vpce.id
    }
  ]

  microservice_lb                    = aws_lb.delius_core_ancillary
  microservice_lb_https_listener_arn = aws_lb_listener.ancillary_https.arn

  alb_listener_rule_host_header = null

  platform_vars = var.platform_vars

  container_image = "${var.platform_vars.environment_management.account_ids["core-shared-services-production"]}.dkr.ecr.eu-west-2.amazonaws.com/delius-core-password-management:${var.delius_microservice_configs.pwm.image_tag}"
  account_config  = var.account_config
  account_info    = var.account_info

  target_group_protocol_version = "HTTP1"

  alb_health_check = {
    path                 = "/"
    healthy_threshold    = 5
    interval             = 30
    protocol             = "HTTP"
    unhealthy_threshold  = 5
    matcher              = "200-499"
    timeout              = 10
    grace_period_seconds = 180
  }

  container_cpu                      = var.delius_microservice_configs.pwm.container_cpu
  container_memory                   = var.delius_microservice_configs.pwm.container_memory
  deployment_maximum_percent         = 200
  deployment_minimum_healthy_percent = 100

  # Define secrets here - override them by adding them to the container_secrets list eg var.delius_microservice_configs.pwm.container_secrets
  container_secrets_default = {
    "CONFIG_PASSWORD" : nonsensitive(aws_ssm_parameter.delius_core_pwm_config_password.arn),
    "LDAP_PASSWORD" : nonsensitive(aws_ssm_parameter.ldap_admin_password.arn),
    "SECURITY_KEY" : nonsensitive(aws_ssm_parameter.security_key.arn),
    "SES_JSON" : aws_secretsmanager_secret.pwm_smtp.arn
  }

  container_secrets_env_specific = try(var.delius_microservice_configs.pwm.container_secrets_env_specific, {})

  container_vars_default = merge(
    {
      "CONFIG_XML_BASE64" = base64encode(templatefile("${path.module}/templates/PwmConfiguration.xml.tpl", {
        ldap_host_url      = "ldap://${module.ldap_ecs.nlb_service_r53_record}:${var.ldap_config.port}"
        ldap_user          = nonsensitive(aws_ssm_parameter.ldap_principal.arn)
        pwm_url            = "https://pwm.${var.env_name}.${var.account_config.dns_suffix}"
        email_from_address = "no-reply@${aws_ses_domain_identity.pwm.domain}"
        email_smtp_address = local.pwm_mail_manager_smtp_endpoint
      }))
      "JAVA_OPTS"         = "-Xmx${floor(var.delius_microservice_configs.pwm.container_memory * 0.75)}m -Xms${floor(var.delius_microservice_configs.pwm.container_memory * 0.25)}m"
      "JAVA_TOOL_OPTIONS" = "-XX:-UseBASE64Intrinsics"
    }
  )
  container_vars_env_specific = try(var.delius_microservice_configs.pwm.container_vars_env_specific, {})

  ignore_changes_service_task_definition = true

  providers = {
    aws.core-vpc              = aws.core-vpc
    aws.core-network-services = aws.core-network-services
  }

  log_error_pattern = "ERROR"

  log_error_threshold_config = {
    critical = {
      threshold = 20
      period    = 180
    }
  }
  ecs_monitoring_anomaly_detection_thresholds = {
    memory = 5
    cpu    = 20
  }

  sns_topic_arn           = aws_sns_topic.delius_core_alarms.arn
  frontend_lb_arn_suffix  = aws_lb.delius_core_ancillary.arn_suffix
  enable_platform_backups = var.enable_platform_backups
}

resource "aws_lb_listener_rule" "ancillary_listener_rule" {
  listener_arn = aws_lb_listener.ancillary_https.arn
  priority     = 10

  condition {
    host_header {
      values = [
        var.env_name == "prod" ? "password-reset.probation.service.justice.gov.uk" : "password-reset.${var.environment_config.migration_environment_short_name}.probation.service.justice.gov.uk",
        "pwm.${var.env_name}.${var.account_config.dns_suffix}"
      ]
    }
  }

  action {
    type             = "forward"
    target_group_arn = module.pwm.target_group_arn
  }
}

#############
### Certs ###
#############
resource "aws_acm_certificate" "pwm_legacy" {
  count = var.env_name != "prod" ? 1 : 0

  domain_name       = "password-reset.${var.environment_config.migration_environment_short_name}.probation.service.justice.gov.uk"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_listener_certificate" "pwm_legacy" {
  count = var.env_name != "prod" ? 1 : 0

  listener_arn    = aws_lb_listener.ancillary_https.arn
  certificate_arn = aws_acm_certificate.pwm_legacy[0].arn
}

resource "aws_acm_certificate" "pwm_legacy_prod" {
  count = var.env_name == "prod" ? 1 : 0

  domain_name       = "password-reset.probation.service.justice.gov.uk"
  validation_method = "DNS"

  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_lb_listener_certificate" "pwm_legacy_prod" {
  count = var.env_name == "prod" ? 1 : 0

  listener_arn    = aws_lb_listener.ancillary_https.arn
  certificate_arn = aws_acm_certificate.pwm_legacy_prod[0].arn
}

#############
#### SSM ####
#############
resource "aws_ssm_parameter" "security_key" {
  #checkov:skip=CKV_AWS_337: "Standard KMS is fine"
  name  = "/${var.env_name}/pwm/security_key"
  type  = "SecureString"
  value = random_id.security_key.hex
}

resource "random_id" "security_key" {
  keepers = {
    image_tag = var.delius_microservice_configs.pwm.image_tag
  }
  byte_length = 32
}

#############
# SES
#############
resource "aws_ses_domain_identity" "pwm" {
  domain = "pwm.${var.env_name}.${var.account_config.dns_suffix}"
}

resource "aws_ses_domain_identity_verification" "pwm" {
  domain = "pwm.${var.env_name}.${var.account_config.dns_suffix}"
}

resource "aws_route53_record" "pwm_ses_verification_record" {
  provider = aws.core-vpc
  zone_id  = var.account_config.route53_external_zone.zone_id
  name     = "_amazonses.${aws_ses_domain_identity.pwm.id}"
  type     = "TXT"
  ttl      = "600"
  records  = [aws_ses_domain_identity.pwm.verification_token]
}

resource "aws_ses_domain_identity_verification" "pwm_ses_verification" {
  domain     = aws_ses_domain_identity.pwm.id
  depends_on = [aws_route53_record.pwm_ses_verification_record]
}


resource "aws_ses_domain_dkim" "pwm" {
  domain = aws_ses_domain_identity.pwm.domain
}

resource "aws_route53_record" "pwm_amazonses_dkim_record" {
  provider = aws.core-vpc
  count    = 3
  zone_id  = var.account_config.route53_external_zone.zone_id
  name     = "${aws_ses_domain_dkim.pwm.dkim_tokens[count.index]}._domainkey.pwm.${var.env_name}.${var.account_info.application_name}"
  type     = "CNAME"
  ttl      = "600"
  records  = ["${aws_ses_domain_dkim.pwm.dkim_tokens[count.index]}.dkim.amazonses.com"]
}

resource "aws_route53_record" "pwm_amazonses_dmarc_record" {
  provider = aws.core-vpc
  zone_id  = var.account_config.route53_external_zone.zone_id
  name     = "_dmarc.pwm.${var.env_name}.${var.account_config.dns_suffix}"
  type     = "TXT"
  ttl      = "600"
  records  = ["v=DMARC1; p=none;"]
}

#####################
# SES SMTP User
#####################
resource "aws_iam_user" "pwm_ses_smtp_user" {
  #checkov:skip=CKV_AWS_273: "SES SMTP authentication requires IAM user credentials; no human access is granted"
  name = "${var.env_name}-pwm-smtp-user"
}

resource "aws_iam_access_key" "pwm_ses_smtp_user" {
  user = aws_iam_user.pwm_ses_smtp_user.name
}

resource "aws_iam_user_policy" "pwm_ses_smtp_user" {
  #checkov:skip=CKV_AWS_355: "SES email-sending APIs intentionally use Resource "*" because this dedicated SMTP user must be able to send from any verified SES identity""
  #checkov:skip=CKV_AWS_40: "SES SMTP credentials require an IAM user; this inline policy is intentionally attached directly to the dedicated SMTP user"
  #checkov:skip=CKV_AWS_290: "Resource "*" is required for SES SendEmail and SendRawEmail actions, as they do not support resource-level permissions"
  name = "${var.env_name}-pwm-ses-smtp-user-policy"
  user = aws_iam_user.pwm_ses_smtp_user.name

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect = "Allow",
        Action = [
          "ses:SendRawEmail",
          "ses:SendEmail"
        ],
        Resource = "*"
      }
    ]
  })
}

resource "aws_ssm_parameter" "pwm_ses_smtp_user" {
  #checkov:skip=CKV_AWS_337: "Standard KMS is fine"
  name = "/${var.env_name}/pwm/ses_smtp"
  type = "SecureString"
  value = jsonencode({
    user              = aws_iam_user.pwm_ses_smtp_user.name,
    key               = aws_iam_access_key.pwm_ses_smtp_user.id,
    secret            = aws_iam_access_key.pwm_ses_smtp_user.secret
    ses_smtp_user     = aws_iam_access_key.pwm_ses_smtp_user.id
    ses_smtp_password = aws_iam_access_key.pwm_ses_smtp_user.ses_smtp_password_v4
  })
}

#####################
# Mail Manager
#####################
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
        Resource = aws_ses_domain_identity.pwm.arn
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
  vpc_id      = var.account_config.shared_vpc_id

  ingress {
    description     = "SMTP from PWM ECS tasks"
    protocol        = "tcp"
    from_port       = 587
    to_port         = 587
    security_groups = [module.pwm.service_security_group_id]
  }
}

resource "aws_vpc_endpoint" "pwm_mail_manager" {
  vpc_id              = var.account_config.shared_vpc_id
  vpc_endpoint_type   = "Interface"
  service_name        = "com.amazonaws.${data.aws_region.current.region}.mail-manager-smtp.auth"
  subnet_ids          = var.account_config.ordered_private_subnet_ids
  security_group_ids  = [aws_security_group.pwm_mail_manager_vpce.id]
  private_dns_enabled = false
}

locals {
  # Ensures that only the regional DNS name is returned i.e. not the AZ specific ones
  pwm_mail_manager_smtp_endpoint = one([for entry in aws_vpc_endpoint.pwm_mail_manager.dns_entry : entry.dns_name if !can(regex("vpce-[0-9a-f]+-[a-z0-9]+\\.", entry.dns_name))])
}

resource "aws_route53_record" "pwm_mail_manager" {
  provider = aws.core-vpc
  zone_id  = var.account_config.route53_inner_zone.zone_id
  name     = "smtp-relay.internal"
  type     = "CNAME"
  ttl      = 60
  records  = [local.pwm_mail_manager_smtp_endpoint]
}