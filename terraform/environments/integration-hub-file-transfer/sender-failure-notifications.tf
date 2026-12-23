locals {
  slack_failure_topic_names = module.file_dispatch_configuration.slack_failure_topic_names
  sender_failure_prefixes = flatten([
    for identity, routes in local.file_dispatch_prefixes : [
      for prefix, route in routes : { prefix = "${identity}${prefix}" }
      if try(contains(keys(local.slack_failure_topic_names), route.failure_notifications.slack), false)
    ]
  ])
  sender_failure_enabled = length(local.sender_failure_prefixes) > 0
  sender_identities      = toset([for match in local.sender_failure_prefixes : split("/", match.prefix)[0]])
}

# Keep opted-out prefixes so removing one changes the revision checked against the upload receipt.
resource "aws_ssm_parameter" "sender_routes" {
  for_each = local.sender_identities
  name     = "/${local.application_name}/${local.environment}/sender-notifications/${each.key}"
  type     = "String"
  value = jsonencode({ for prefix, route in local.file_dispatch_prefixes[each.key] :
    "${each.key}${prefix}" => try(route.failure_notifications.slack, null) == null ? null : {
      recipient = route.failure_notifications.slack
      secret    = module.secrets_file_dispatch_prefix["${local.file_dispatch_secret_name_prefix}${each.key}${prefix}"].secret_arn
      topic     = module.sns_sender_failures[local.slack_failure_topic_names[route.failure_notifications.slack]].topic_arn
    }
  })
  tags = local.tags
}

module "sns_sender_failures" {
  source   = "terraform-aws-modules/sns/aws"
  version  = "7.2.0"
  for_each = toset(values(local.slack_failure_topic_names))

  name              = each.key
  kms_master_key_id = module.kms_sns.key_arn
  tags              = local.tags
}

resource "aws_iam_policy" "failure_notifications_only" {
  count = length(module.file_dispatch_configuration.slack_failure_only_channels) > 0 ? 1 : 0
  name  = "${local.application_name}-failure-notifications-only"
  policy = jsonencode({
    Version   = "2012-10-17"
    Statement = [{ Effect = "Deny", Action = "*", Resource = "*" }]
  })
  tags = local.tags
}

module "chatbot_failure_notifications" {
  source   = "github.com/ministryofjustice/modernisation-platform-terraform-aws-chatbot?ref=0ec33c7bfde5649af3c23d0834ea85c849edf3ac" # v3.0.0
  for_each = module.file_dispatch_configuration.slack_failure_only_channels

  application_name    = "${local.application_name}-${each.key}"
  slack_channel_id    = each.value.slack_channel_id
  slack_team_id       = each.value.slack_team_id
  sns_topic_arns      = [module.sns_sender_failures[local.slack_failure_topic_names[each.key]].topic_arn]
  managed_policy_arns = []
  guardrail_policies  = [aws_iam_policy.failure_notifications_only[0].arn]
  tags                = local.tags
}

resource "aws_cloudwatch_event_rule" "sender_failures" {
  count          = local.sender_failure_enabled ? 1 : 0
  name           = "sender-failure-notifications"
  event_bus_name = module.eventbridge_file_transfer_bus.eventbridge_bus_name
  event_pattern = jsonencode({
    account = [data.aws_caller_identity.current.account_id]
    source  = ["uk.gov.justice.service.managed-file-transfer"]
    "$or" = [
      {
        "detail-type" = ["FileRouted.v1"]
        detail = { data = {
          route             = ["quarantine"]
          scanResultStatus  = ["THREATS_FOUND"]
          sourceDeleted     = [true]
          destinationObject = { key = local.sender_failure_prefixes }
        } }
      },
      {
        "detail-type" = ["FileManualInterventionRequired.v1"]
        detail        = { data = { reasonCode = ["ACTION_FAILED", "UNSUPPORTED_SCAN_RESULT", "PROCESSING_ERROR"], object = { key = local.sender_failure_prefixes } } }
      },
    ]
  })
  tags = local.tags
}

module "lambda_sender_failures" {
  source  = "terraform-aws-modules/lambda/aws"
  version = "8.13.3"
  count   = local.sender_failure_enabled ? 1 : 0

  function_name                     = "${local.application_name}-sender-failures"
  description                       = "Notify the configured sender channel about evidenced file transfer failures"
  architectures                     = ["arm64"]
  runtime                           = "python3.14"
  handler                           = "lambda_function.lambda_handler"
  source_path                       = ["lambda/sender-failures", "lambda/file-action-execution-requested-adapter/dispatcher.py"]
  timeout                           = 30
  ignore_source_code_hash           = true
  cloudwatch_logs_kms_key_id        = module.kms_cloudwatch_logs.key_arn
  cloudwatch_logs_retention_in_days = local.cloudwatch_retention_days
  attach_dead_letter_policy         = true
  dead_letter_target_arn            = module.sqs_eventbridge_file_transfer_workflow_dlq.queue_arn
  create_async_event_config         = true
  maximum_event_age_in_seconds      = 21600
  maximum_retry_attempts            = 2

  create_current_version_async_event_config = false

  environment_variables = {
    EXPECTED_ACCOUNT            = data.aws_caller_identity.current.account_id
    BUCKET_PREFIX               = "${local.application_name}-${local.environment}-"
    IDEMPOTENCY_TABLE           = module.dynamodb_adapter_idempotency.dynamodb_table_id
    WORKFLOW_TABLE              = module.dynamodb_file_transfer_idempotency.dynamodb_table_id
    DISPATCH_SECRET_NAME_PREFIX = local.file_dispatch_secret_name_prefix
    SENDER_PARAMETERS           = jsonencode({ for identity, parameter in aws_ssm_parameter.sender_routes : identity => parameter.name })
  }
  attach_policy_statements = true
  policy_statements = {
    notify = {
      actions   = ["sns:Publish"]
      resources = [for topic in module.sns_sender_failures : topic.topic_arn]
    }
    deduplicate = {
      actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem"]
      resources = [module.dynamodb_adapter_idempotency.dynamodb_table_arn]
      condition = [
        { test = "ForAllValues:StringLike", variable = "dynamodb:LeadingKeys", values = ["sender-failure:*"] },
        { test = "Null", variable = "dynamodb:LeadingKeys", values = ["false"] },
      ]
    }
    read_receipt = {
      actions   = ["dynamodb:GetItem"]
      resources = [module.dynamodb_file_transfer_idempotency.dynamodb_table_arn]
      condition = [
        {
          test     = "ForAllValues:StringEquals"
          variable = "dynamodb:Attributes"
          values   = ["concurrencyId", "operation", "file_id", "source_key", "source_bucket", "received_at"]
        },
        { test = "Null", variable = "dynamodb:Attributes", values = ["false"] },
      ]
    }
    read_sender_routes = {
      actions   = ["ssm:GetParameter"]
      resources = [for parameter in aws_ssm_parameter.sender_routes : parameter.arn]
    }
    read_dispatch = {
      actions = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
      resources = [for identity in local.sender_identities :
        "arn:aws:secretsmanager:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:secret:${local.file_dispatch_secret_name_prefix}${identity}/*"
      ]
    }
    decrypt_dispatch = {
      actions   = ["kms:Decrypt"]
      resources = [module.kms_secrets.key_arn]
    }
    encryption = {
      actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
      resources = [module.kms_sns.key_arn, module.kms_sqs.key_arn]
    }
  }
  tags = local.tags
}

resource "aws_lambda_permission" "sender_failures" {
  count         = local.sender_failure_enabled ? 1 : 0
  statement_id  = "AllowSenderFailureRule"
  action        = "lambda:InvokeFunction"
  function_name = module.lambda_sender_failures[0].lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.sender_failures[0].arn
}

resource "aws_cloudwatch_event_target" "sender_failures" {
  count          = local.sender_failure_enabled ? 1 : 0
  event_bus_name = aws_cloudwatch_event_rule.sender_failures[0].event_bus_name
  rule           = aws_cloudwatch_event_rule.sender_failures[0].name
  arn            = module.lambda_sender_failures[0].lambda_function_arn
  dead_letter_config { arn = module.sqs_eventbridge_file_transfer_workflow_dlq.queue_arn }
  retry_policy {
    maximum_event_age_in_seconds = 21600
    maximum_retry_attempts       = 185
  }
  depends_on = [aws_lambda_permission.sender_failures]
}
