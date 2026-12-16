# AWS Secrets Manager - OIA Secrets

# OIA AWS Secrets

resource "aws_secretsmanager_secret" "oia_secrets" {
  count       = local.is-development ? 1 : 0
  name        = "${local.application_name}-sandbox-secrets"
  description = "OIA Secrets"
}

resource "aws_secretsmanager_secret_version" "oia_secrets" {
  count     = local.is-development ? 1 : 0
  secret_id = aws_secretsmanager_secret.oia_secrets[0].id
  secret_string = jsonencode({
    "guardduty_slack_channel_id"      = "",
    "cloudwatch_slack_channel_id"     = "",
    "slack_channel_webhook"           = "",
    "slack_channel_webhook_guardduty" = ""
  })

  # lifecycle {
  #   ignore_changes = [
  #     secret_string
  #   ]
  # }
}

data "aws_secretsmanager_secret_version" "oia_secrets" {
  count     = local.is-development ? 1 : 0
  secret_id = aws_secretsmanager_secret.oia_secrets[0].id
}

# # IP Secrets
# resource "aws_secretsmanager_secret" "ip_secrets" {
#   name        = "${local.application_name}-ip-secrets"
#   description = "IP Address List Secrets"
# }

# data "aws_secretsmanager_secret_version" "ip_secrets" {
#   secret_id = aws_secretsmanager_secret.ip_secrets.id
# }
