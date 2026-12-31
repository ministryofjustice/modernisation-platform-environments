data "aws_kms_key" "logs" {
  key_id = "alias/logs/${local.application_name}-${local.environment}"
}

data "aws_kms_key" "secrets" {
  key_id = "alias/secrets/${local.application_name}-${local.environment}"
}

data "aws_kms_key" "slack_topics" {
  count  = length(local.pickup_topic_arns) > 0 ? 1 : 0
  key_id = "alias/sns/${local.application_name}-${local.environment}"
}

data "aws_secretsmanager_secret" "dispatch" {
  for_each = local.recipients
  name     = "${local.application_name}/file-dispatch/${each.value.prefix}"

  lifecycle {
    precondition {
      condition     = contains(keys(module.dispatch_configuration.entries), each.value.prefix)
      error_message = "Each pickup prefix must have an existing shared dispatch entry; deploy its secret from root first."
    }
  }
}

module "lambda_notifier" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source        = "terraform-aws-modules/lambda/aws"
  version       = "8.13.3"
  function_name = local.pattern_name
  role_name     = local.pattern_name
  description   = "Notify recipients in Slack with an authenticated file-transfer portal link"
  runtime       = "python3.14"
  architectures = ["arm64"]
  handler       = "handler.lambda_handler"
  source_path   = [{ path = "${path.module}/lambda/notifier", patterns = ["!tests/.*", "!.*__pycache__/.*"] }]
  # Match the other delivery components: the content-derived package filename
  # tracks code changes without comparing rebuilt ZIP bytes during apply.
  ignore_source_code_hash           = true
  timeout                           = 900
  memory_size                       = 512
  cloudwatch_logs_retention_in_days = 90
  cloudwatch_logs_kms_key_id        = data.aws_kms_key.logs.arn
  attach_tracing_policy             = true
  tracing_mode                      = "Active"
  environment_variables = {
    IDEMPOTENCY_TABLE = module.dynamodb_notifications.dynamodb_table_id
    DISPATCH_RECEIPTS = local.dispatch_receipts
    CONFIG = jsonencode({
      queue_arn      = module.sqs_notifications.queue_arn
      topic_arn      = module.sns_notifications.topic_arn
      account        = data.aws_caller_identity.current.account_id
      clean_bucket   = "${local.application_name}-${local.environment}-clean"
      portal_url     = local.portal_url
      routes         = local.routes
      pickup_bucket  = module.s3_pickup.s3_bucket_id
      pickup_kms_key = module.kms_notifications_pipeline.key_arn
      event_bus_name = data.aws_cloudwatch_event_bus.file_transfer.name
    })
  }
  attach_policy_statements = true
  policy_statements = merge({
    queue = {
      actions   = ["sqs:ReceiveMessage", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:ChangeMessageVisibility"]
      resources = [module.sqs_notifications.queue_arn]
    }
    decrypt = {
      actions   = ["kms:Decrypt"]
      resources = [module.kms_notifications_pipeline.key_arn]
    }
    deduplicate = {
      actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem"]
      resources = [module.dynamodb_notifications.dynamodb_table_arn]
    }
    read_pickup_decisions = {
      actions   = ["dynamodb:GetItem"]
      resources = ["arn:aws:dynamodb:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/${local.dispatch_receipts}"]
      condition = [
        { test = "ForAllValues:StringLike", variable = "dynamodb:LeadingKeys", values = ["pickup-decision:*"] },
        { test = "Null", variable = "dynamodb:LeadingKeys", values = ["false"] },
      ]
    }
    read_preferences = {
      actions   = ["ssm:GetParameter"]
      resources = ["arn:aws:ssm:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:parameter/${local.application_name}/${local.environment}/pickup-notifications/*"]
    }
    }, { for name, statement in {
      read_clean = {
        actions   = ["s3:GetObjectVersion"]
        resources = [for recipient in local.recipients : "arn:aws:s3:::${local.application_name}-${local.environment}-clean/${recipient.prefix}*"]
      }
      decrypt_clean = {
        actions   = ["kms:Decrypt"]
        resources = [data.aws_kms_key.clean.arn]
      }
      retain_pickup = {
        actions   = ["s3:PutObject", "s3:AbortMultipartUpload"]
        resources = ["${module.s3_pickup.s3_bucket_arn}/*"]
      }
      encrypt_pickup = {
        actions   = ["kms:GenerateDataKey"]
        resources = [module.kms_notifications_pipeline.key_arn]
      }
      publish_completion = {
        actions   = ["events:PutEvents"]
        resources = [data.aws_cloudwatch_event_bus.file_transfer.arn]
      }
      secrets = {
        actions   = ["secretsmanager:GetSecretValue"]
        resources = [for secret in data.aws_secretsmanager_secret.dispatch : secret.arn]
      }
      decrypt_secrets = {
        actions   = ["kms:Decrypt"]
        resources = [data.aws_kms_key.secrets.arn]
      }
      } : name => statement if length(local.recipients) > 0 }, [for slack_key in data.aws_kms_key.slack_topics : {
      publish_slack = {
        actions   = ["sns:Publish"]
        resources = values(local.pickup_topic_arns)
      }
      encrypt_slack = {
        actions   = ["kms:GenerateDataKey", "kms:Decrypt"]
        resources = [slack_key.arn]
        condition = [{
          test     = "StringEquals"
          variable = "kms:EncryptionContext:aws:sns:topicArn"
          values   = values(local.pickup_topic_arns)
        }]
      }
  }]...)
  tags = local.tags
}

resource "aws_lambda_event_source_mapping" "notifications" {
  event_source_arn        = module.sqs_notifications.queue_arn
  function_name           = module.lambda_notifier.lambda_function_arn
  batch_size              = 1
  function_response_types = ["ReportBatchItemFailures"]
  scaling_config { maximum_concurrency = 2 }
  # Empty configuration deploys an inert pipeline, with no recipient access.
  enabled = length(local.recipients) > 0
}
