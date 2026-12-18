locals {
  create_mail_manager = contains(["dev", "test"], var.env_name)
}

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
  ecs_service_egress_security_group_ids = concat(
    [
      {
        ip_protocol = "tcp"
        port        = 389
        cidr_ipv4   = var.account_config.shared_vpc_cidr
      },
      {
        ip_protocol = "tcp"
        port        = 25
        cidr_ipv4   = "10.180.104.0/22"
      },
      {
        ip_protocol = "tcp"
        port        = 587
        cidr_ipv4   = "0.0.0.0/0"
      }
    ],
    local.create_mail_manager ? [] : [
      {
        ip_protocol = "tcp"
        port        = 465
        cidr_ipv4   = "0.0.0.0/0"
      }
    ]
  )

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
    "SES_JSON" : local.create_mail_manager ? module.mail_manager[0].smtp_credentials_secret_arn : nonsensitive(aws_ssm_parameter.pwm_ses_smtp_user[0].arn)
  }

  container_secrets_env_specific = try(var.delius_microservice_configs.pwm.container_secrets_env_specific, {})

  container_vars_default = merge(
    {
      "CONFIG_XML_BASE64" = base64encode(templatefile("${path.module}/templates/PwmConfiguration.xml.tpl", {
        ldap_host_url      = "ldap://${module.ldap_ecs.nlb_service_r53_record}:${var.ldap_config.port}"
        ldap_user          = nonsensitive(aws_ssm_parameter.ldap_principal.arn)
        pwm_url            = "https://pwm.${var.env_name}.${var.account_config.dns_suffix}"
        email_from_address = "no-reply@${aws_ses_domain_identity.pwm.domain}"
        email_smtp_address = local.create_mail_manager ? module.mail_manager[0].dns_name : "email-smtp.eu-west-2.amazonaws.com"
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
moved {
  from = aws_iam_user.pwm_ses_smtp_user
  to   = aws_iam_user.pwm_ses_smtp_user[0]
}

moved {
  from = aws_iam_access_key.pwm_ses_smtp_user
  to   = aws_iam_access_key.pwm_ses_smtp_user[0]
}

moved {
  from = aws_iam_user_policy.pwm_ses_smtp_user
  to   = aws_iam_user_policy.pwm_ses_smtp_user[0]
}

moved {
  from = aws_ssm_parameter.pwm_ses_smtp
  to   = aws_ssm_parameter.pwm_ses_smtp[0]
}
resource "aws_iam_user" "pwm_ses_smtp_user" {
  #checkov:skip=CKV_AWS_273: "SES SMTP authentication requires IAM user credentials; no human access is granted"
  count = local.create_mail_manager ? 0 : 1
  name  = "${var.env_name}-pwm-smtp-user"
}

resource "aws_iam_access_key" "pwm_ses_smtp_user" {
  count = local.create_mail_manager ? 0 : 1
  user  = aws_iam_user.pwm_ses_smtp_user[0].name
}

resource "aws_iam_user_policy" "pwm_ses_smtp_user" {
  #checkov:skip=CKV_AWS_355: "SES email-sending APIs intentionally use Resource "*" because this dedicated SMTP user must be able to send from any verified SES identity""
  #checkov:skip=CKV_AWS_40: "SES SMTP credentials require an IAM user; this inline policy is intentionally attached directly to the dedicated SMTP user"
  #checkov:skip=CKV_AWS_290: "Resource "*" is required for SES SendEmail and SendRawEmail actions, as they do not support resource-level permissions"
  count = local.create_mail_manager ? 0 : 1
  name  = "${var.env_name}-pwm-ses-smtp-user-policy"
  user  = aws_iam_user.pwm_ses_smtp_user[0].name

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
  count = local.create_mail_manager ? 0 : 1
  name  = "/${var.env_name}/pwm/ses_smtp"
  type  = "SecureString"
  value = jsonencode({
    user              = aws_iam_user.pwm_ses_smtp_user[0].name,
    key               = aws_iam_access_key.pwm_ses_smtp_user[0].id,
    secret            = aws_iam_access_key.pwm_ses_smtp_user[0].secret
    ses_smtp_user     = aws_iam_access_key.pwm_ses_smtp_user[0].id
    ses_smtp_password = aws_iam_access_key.pwm_ses_smtp_user[0].ses_smtp_password_v4
  })
}

#####################
# Mail Manager
#####################
# Preferred method for creating PWM's SES auth credentials
module "mail_manager" {
  count  = local.create_mail_manager ? 1 : 0
  source = "../helpers/mail_manager"

  providers = {
    aws                        = aws
    aws.core-vpc               = aws.core-vpc
  }

  env_name                = var.env_name
  vpc_id                  = var.account_config.shared_vpc_id
  subnet_ids              = var.account_config.ordered_private_subnet_ids
  route53_inner_zone_name = var.account_config.route53_inner_zone.name
  route53_inner_zone_id   = var.account_config.route53_inner_zone.zone_id
  ses_domain_identity_arn = aws_ses_domain_identity.pwm.arn
}