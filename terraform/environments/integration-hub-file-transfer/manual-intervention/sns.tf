module "sns_ingest" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/sns/aws"
  version = "7.2.0"

  name                = "${local.pattern_name}-ingest"
  kms_master_key_id   = module.kms_manual_intervention.key_arn
  create_topic_policy = false

  tags = local.tags
}

data "aws_iam_policy_document" "sns_ingest" {
  statement {
    sid     = "AllowEventBridgePublish"
    effect  = "Allow"
    actions = ["sns:Publish"]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    resources = [module.sns_ingest.topic_arn]

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values = [
        module.eventbridge_manual_intervention.eventbridge_rule_arns["manual-intervention-investigation"],
        module.eventbridge_manual_intervention.eventbridge_rule_arns["manual-intervention-action-failed"],
      ]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "ingest" {
  arn    = module.sns_ingest.topic_arn
  policy = data.aws_iam_policy_document.sns_ingest.json
}

resource "aws_sns_topic_subscription" "ingest" {
  topic_arn            = module.sns_ingest.topic_arn
  protocol             = "sqs"
  endpoint             = module.sqs_ingest.queue_arn
  raw_message_delivery = false
  redrive_policy = jsonencode({
    deadLetterTargetArn = module.sqs_ingest_sns_dlq.queue_arn
  })
}

module "sns_notify" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/sns/aws"
  version = "7.2.0"

  name                = "${local.pattern_name}-notify"
  kms_master_key_id   = module.kms_manual_intervention.key_arn
  create_topic_policy = false

  tags = local.tags
}

data "aws_iam_policy_document" "sns_notify" {
  statement {
    sid     = "AllowEventBridgePublish"
    effect  = "Allow"
    actions = ["sns:Publish"]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    resources = [module.sns_notify.topic_arn]

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [module.eventbridge_manual_intervention.eventbridge_rule_arns["manual-intervention-notify"]]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_sns_topic_policy" "notify" {
  arn    = module.sns_notify.topic_arn
  policy = data.aws_iam_policy_document.sns_notify.json
}

resource "aws_sns_topic_subscription" "notify" {
  topic_arn            = module.sns_notify.topic_arn
  protocol             = "sqs"
  endpoint             = module.sqs_notify.queue_arn
  raw_message_delivery = false
  redrive_policy = jsonencode({
    deadLetterTargetArn = module.sqs_notify_sns_dlq.queue_arn
  })
}
