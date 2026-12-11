module "sqs_ingest_dlq" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/sqs/aws"
  version = "5.2.2"

  name                       = "${local.pattern_name}-ingest-dlq"
  use_name_prefix            = false
  create_dlq                 = false
  create_queue_policy        = false
  kms_master_key_id          = module.kms_manual_intervention.key_arn
  message_retention_seconds  = 1209600
  visibility_timeout_seconds = 360
  receive_wait_time_seconds  = 20

  tags = local.tags
}

module "sqs_ingest_eventbridge_dlq" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/sqs/aws"
  version = "5.2.2"

  name                       = "${local.pattern_name}-ingest-eventbridge-dlq"
  use_name_prefix            = false
  create_dlq                 = false
  create_queue_policy        = false
  kms_master_key_id          = module.kms_manual_intervention.key_arn
  message_retention_seconds  = 1209600
  visibility_timeout_seconds = 360
  receive_wait_time_seconds  = 20

  tags = local.tags
}

module "sqs_ingest_sns_dlq" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/sqs/aws"
  version = "5.2.2"

  name                       = "${local.pattern_name}-ingest-sns-dlq"
  use_name_prefix            = false
  create_dlq                 = false
  create_queue_policy        = false
  kms_master_key_id          = module.kms_manual_intervention.key_arn
  message_retention_seconds  = 1209600
  visibility_timeout_seconds = 360
  receive_wait_time_seconds  = 20

  tags = local.tags
}

module "sqs_ingest" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/sqs/aws"
  version = "5.2.2"

  name                       = "${local.pattern_name}-ingest"
  use_name_prefix            = false
  create_dlq                 = false
  create_queue_policy        = false
  kms_master_key_id          = module.kms_manual_intervention.key_arn
  message_retention_seconds  = 345600
  visibility_timeout_seconds = 360
  receive_wait_time_seconds  = 20
  redrive_policy = {
    deadLetterTargetArn = module.sqs_ingest_dlq.queue_arn
    maxReceiveCount     = 5
  }

  tags = local.tags
}

data "aws_iam_policy_document" "sqs_ingest" {
  statement {
    sid     = "AllowSNSPublish"
    effect  = "Allow"
    actions = ["sqs:SendMessage"]

    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }

    resources = [module.sqs_ingest.queue_arn]

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [module.sns_ingest.topic_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_sqs_queue_policy" "ingest" {
  queue_url = module.sqs_ingest.queue_url
  policy    = data.aws_iam_policy_document.sqs_ingest.json
}

data "aws_iam_policy_document" "sqs_ingest_eventbridge_dlq" {
  statement {
    sid     = "AllowEventBridgeFailedDeliveries"
    effect  = "Allow"
    actions = ["sqs:SendMessage"]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    resources = [module.sqs_ingest_eventbridge_dlq.queue_arn]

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

resource "aws_sqs_queue_policy" "ingest_eventbridge_dlq" {
  queue_url = module.sqs_ingest_eventbridge_dlq.queue_url
  policy    = data.aws_iam_policy_document.sqs_ingest_eventbridge_dlq.json
}

data "aws_iam_policy_document" "sqs_ingest_sns_dlq" {
  statement {
    sid       = "AllowSNSFailedDeliveries"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = [module.sqs_ingest_sns_dlq.queue_arn]

    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [module.sns_ingest.topic_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_sqs_queue_policy" "ingest_sns_dlq" {
  queue_url = module.sqs_ingest_sns_dlq.queue_url
  policy    = data.aws_iam_policy_document.sqs_ingest_sns_dlq.json
}

resource "aws_sqs_queue_redrive_allow_policy" "ingest" {
  queue_url = module.sqs_ingest_dlq.queue_url
  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [module.sqs_ingest.queue_arn]
  })
}

module "sqs_notify_dlq" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/sqs/aws"
  version = "5.2.2"

  name                       = "${local.pattern_name}-notify-dlq"
  use_name_prefix            = false
  create_dlq                 = false
  create_queue_policy        = false
  kms_master_key_id          = module.kms_manual_intervention.key_arn
  message_retention_seconds  = 1209600
  visibility_timeout_seconds = 360
  receive_wait_time_seconds  = 20

  tags = local.tags
}

module "sqs_notify_eventbridge_dlq" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/sqs/aws"
  version = "5.2.2"

  name                       = "${local.pattern_name}-notify-eventbridge-dlq"
  use_name_prefix            = false
  create_dlq                 = false
  create_queue_policy        = false
  kms_master_key_id          = module.kms_manual_intervention.key_arn
  message_retention_seconds  = 1209600
  visibility_timeout_seconds = 360
  receive_wait_time_seconds  = 20

  tags = local.tags
}

module "sqs_notify_sns_dlq" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/sqs/aws"
  version = "5.2.2"

  name                       = "${local.pattern_name}-notify-sns-dlq"
  use_name_prefix            = false
  create_dlq                 = false
  create_queue_policy        = false
  kms_master_key_id          = module.kms_manual_intervention.key_arn
  message_retention_seconds  = 1209600
  visibility_timeout_seconds = 360
  receive_wait_time_seconds  = 20

  tags = local.tags
}

module "sqs_notify" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/sqs/aws"
  version = "5.2.2"

  name                       = "${local.pattern_name}-notify"
  use_name_prefix            = false
  create_dlq                 = false
  create_queue_policy        = false
  kms_master_key_id          = module.kms_manual_intervention.key_arn
  message_retention_seconds  = 345600
  visibility_timeout_seconds = 360
  receive_wait_time_seconds  = 20
  redrive_policy = {
    deadLetterTargetArn = module.sqs_notify_dlq.queue_arn
    maxReceiveCount     = 5
  }

  tags = local.tags
}

data "aws_iam_policy_document" "sqs_notify" {
  statement {
    sid     = "AllowSNSPublish"
    effect  = "Allow"
    actions = ["sqs:SendMessage"]

    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }

    resources = [module.sqs_notify.queue_arn]

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [module.sns_notify.topic_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_sqs_queue_policy" "notify" {
  queue_url = module.sqs_notify.queue_url
  policy    = data.aws_iam_policy_document.sqs_notify.json
}

data "aws_iam_policy_document" "sqs_notify_eventbridge_dlq" {
  statement {
    sid     = "AllowEventBridgeFailedDeliveries"
    effect  = "Allow"
    actions = ["sqs:SendMessage"]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    resources = [module.sqs_notify_eventbridge_dlq.queue_arn]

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

resource "aws_sqs_queue_policy" "notify_eventbridge_dlq" {
  queue_url = module.sqs_notify_eventbridge_dlq.queue_url
  policy    = data.aws_iam_policy_document.sqs_notify_eventbridge_dlq.json
}

data "aws_iam_policy_document" "sqs_notify_sns_dlq" {
  statement {
    sid       = "AllowSNSFailedDeliveries"
    effect    = "Allow"
    actions   = ["sqs:SendMessage"]
    resources = [module.sqs_notify_sns_dlq.queue_arn]

    principals {
      type        = "Service"
      identifiers = ["sns.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [module.sns_notify.topic_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_sqs_queue_policy" "notify_sns_dlq" {
  queue_url = module.sqs_notify_sns_dlq.queue_url
  policy    = data.aws_iam_policy_document.sqs_notify_sns_dlq.json
}

resource "aws_sqs_queue_redrive_allow_policy" "notify" {
  queue_url = module.sqs_notify_dlq.queue_url
  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [module.sqs_notify.queue_arn]
  })
}
