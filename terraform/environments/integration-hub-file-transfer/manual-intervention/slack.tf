# Separate output topic prevents formatted Slack summaries re-entering the worker queue.
module "sns_slack" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/sns/aws"
  version = "7.2.0"

  name              = "${local.pattern_name}-slack"
  kms_master_key_id = module.kms_manual_intervention.key_arn
  tags              = local.tags
}

module "chatbot_slack" {
  source = "github.com/ministryofjustice/modernisation-platform-terraform-aws-chatbot?ref=0ec33c7bfde5649af3c23d0834ea85c849edf3ac" # v3.0.0
  count  = local.slack_enabled ? 1 : 0

  application_name = "${local.pattern_name}-slack"
  slack_channel_id = local.slack_destination.slack_channel_id
  slack_team_id    = local.slack_destination.slack_team_id
  sns_topic_arns   = [module.sns_slack.topic_arn]
  # Notifications only: no AWS command permissions for channel users.
  managed_policy_arns = []
  guardrail_policies  = [aws_iam_policy.slack_notifications_only.arn]
  tags                = local.tags
}

resource "aws_iam_policy" "slack_notifications_only" {
  name        = "${local.pattern_name}-slack-notifications-only"
  description = "Disable AWS commands through the manual intervention Slack integration"
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Deny", Action = "*", Resource = "*" }]
  })
  tags = local.tags
}
