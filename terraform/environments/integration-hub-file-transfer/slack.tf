locals {
  pickup_preferences = { for id, route in module.file_dispatch_configuration.pickup_recipients : id => {
    recipient = id
    secret    = module.secrets_file_dispatch_prefix["${local.file_dispatch_secret_name_prefix}${route.prefix}"].secret_arn
    topic     = contains(keys(module.sns_pickup_ready), id) ? module.sns_pickup_ready[id].topic_arn : null
  } }
}

resource "aws_ssm_parameter" "pickup_preferences" {
  for_each = local.pickup_preferences
  name     = "/${local.application_name}/${local.environment}/pickup-notifications/${each.key}"
  type     = "String"
  value    = jsonencode(each.value)
  tags     = local.tags
}

module "sns_pickup_ready" {
  source   = "terraform-aws-modules/sns/aws"
  version  = "7.2.0"
  for_each = module.file_dispatch_configuration.slack_pickup_topic_names

  name              = each.value
  kms_master_key_id = module.kms_sns.key_arn
  tags              = local.tags
}

resource "aws_iam_policy" "slack_notifications_only" {
  count = length(module.file_dispatch_configuration.slack_channels) > 0 ? 1 : 0
  name  = "${local.application_name}-slack-notifications-only"
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Deny", Action = "*", Resource = "*" }]
  })
  tags = local.tags
}

module "chatbot_slack" {
  source   = "github.com/ministryofjustice/modernisation-platform-terraform-aws-chatbot?ref=0ec33c7bfde5649af3c23d0834ea85c849edf3ac" # v3.0.0
  for_each = module.file_dispatch_configuration.slack_channels

  application_name = local.application_name
  slack_channel_id = each.value.slack_channel_id
  slack_team_id    = each.value.slack_team_id
  # Both lists reference managed topics so a subscription cannot race topic creation.
  sns_topic_arns = concat(
    [for id in each.value.pickup_ids : module.sns_pickup_ready[id].topic_arn],
    [for id in each.value.failure_ids : module.sns_sender_failures[local.slack_failure_topic_names[id]].topic_arn],
  )
  managed_policy_arns = []
  guardrail_policies  = [aws_iam_policy.slack_notifications_only[0].arn]
  tags                = local.tags
}

moved {
  from = module.chatbot_failure_notifications["test-harness-quarantine"]
  to   = module.chatbot_slack["T02DYEB3A/C0CV19B4FDZ"]
}
