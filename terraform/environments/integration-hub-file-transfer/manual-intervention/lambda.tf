data "aws_kms_key" "logs" {
  key_id = "alias/logs/${local.application_name}-${local.environment}"
}

module "lambda_emitter" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source                            = "terraform-aws-modules/lambda/aws"
  version                           = "8.13.3"
  function_name                     = "${local.pattern_name}-emitter"
  role_name                         = "${local.pattern_name}-emitter"
  description                       = "Emit canonical FileManualInterventionRequired.v1 events for investigation routes and failed deliveries"
  runtime                           = "python3.14"
  architectures                     = ["arm64"]
  handler                           = "handler.lambda_handler"
  source_path                       = [{ path = "${path.module}/lambda/emitter", patterns = ["!tests/.*", "!.*__pycache__/.*"] }]
  ignore_source_code_hash           = true
  timeout                           = 60
  memory_size                       = 256
  cloudwatch_logs_retention_in_days = 90
  cloudwatch_logs_kms_key_id        = data.aws_kms_key.logs.arn
  attach_tracing_policy             = true
  tracing_mode                      = "Active"

  environment_variables = {
    IDEMPOTENCY_TABLE = module.dynamodb_manual_intervention.dynamodb_table_id
    CONFIG = jsonencode({
      queue_arn      = module.sqs_ingest.queue_arn
      topic_arn      = module.sns_ingest.topic_arn
      account        = data.aws_caller_identity.current.account_id
      region         = "eu-west-2"
      event_bus_name = data.aws_cloudwatch_event_bus.file_transfer.name
    })
  }

  attach_policy_statements = true
  policy_statements = {
    queue = {
      actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:ChangeMessageVisibility"]
      resources = [module.sqs_ingest.queue_arn]
    }
    kms = {
      actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
      resources = [module.kms_manual_intervention.key_arn]
    }
    deduplicate = {
      actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem"]
      resources = [module.dynamodb_manual_intervention.dynamodb_table_arn]
    }
    publish_events = {
      actions   = ["events:PutEvents"]
      resources = [data.aws_cloudwatch_event_bus.file_transfer.arn]
    }
  }

  tags = local.tags
}

resource "aws_lambda_event_source_mapping" "emitter" {
  event_source_arn        = module.sqs_ingest.queue_arn
  function_name           = module.lambda_emitter.lambda_function_arn
  batch_size              = 10
  function_response_types = ["ReportBatchItemFailures"]
  scaling_config { maximum_concurrency = 2 }
}

module "lambda_notifier" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source                            = "terraform-aws-modules/lambda/aws"
  version                           = "8.13.3"
  function_name                     = "${local.pattern_name}-notifier"
  role_name                         = "${local.pattern_name}-notifier"
  description                       = "Batch FileManualInterventionRequired.v1 events and send operator summaries to Slack"
  runtime                           = "python3.14"
  architectures                     = ["arm64"]
  handler                           = "handler.lambda_handler"
  source_path                       = [{ path = "${path.module}/lambda/notifier", patterns = ["!tests/.*", "!.*__pycache__/.*"] }]
  ignore_source_code_hash           = true
  timeout                           = 60
  memory_size                       = 256
  cloudwatch_logs_retention_in_days = 90
  cloudwatch_logs_kms_key_id        = data.aws_kms_key.logs.arn
  attach_tracing_policy             = true
  tracing_mode                      = "Active"

  environment_variables = {
    IDEMPOTENCY_TABLE = module.dynamodb_manual_intervention.dynamodb_table_id
    CONFIG = jsonencode({
      queue_arn       = module.sqs_notify.queue_arn
      topic_arn       = module.sns_notify.topic_arn
      slack_topic_arn = module.sns_slack.topic_arn
      account         = data.aws_caller_identity.current.account_id
      region          = "eu-west-2"
      environment     = local.environment
    })
  }

  attach_policy_statements = true
  policy_statements = {
    queue = {
      actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:ChangeMessageVisibility"]
      resources = [module.sqs_notify.queue_arn]
    }
    kms = {
      actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
      resources = [module.kms_manual_intervention.key_arn]
    }
    deduplicate = {
      actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem"]
      resources = [module.dynamodb_manual_intervention.dynamodb_table_arn]
    }
    publish_slack = {
      actions   = ["sns:Publish"]
      resources = [module.sns_slack.topic_arn]
    }
  }

  tags = local.tags
}

resource "aws_lambda_event_source_mapping" "notifier" {
  event_source_arn                   = module.sqs_notify.queue_arn
  function_name                      = module.lambda_notifier.lambda_function_arn
  batch_size                         = local.notify_batch_size
  maximum_batching_window_in_seconds = local.notify_batching_window_seconds
  function_response_types            = ["ReportBatchItemFailures"]
  scaling_config { maximum_concurrency = 1 }
  # Keep the notification consumer inert when no Slack channel is configured for this environment.
  enabled = local.slack_enabled
}
