data "aws_kms_key" "secrets" {
  key_id = "alias/secrets/${terraform.workspace}"
}

data "aws_kms_key" "logs" {
  key_id = "alias/logs/${terraform.workspace}"
}

module "lambda_file_mover" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/lambda/aws"
  version = "8.13.3"

  architectures                     = ["arm64"]
  attach_tracing_policy             = true
  attach_network_policy             = true
  build_in_docker                   = true
  docker_additional_options         = local.lambda_docker_additional_options
  cloudwatch_logs_kms_key_id        = data.aws_kms_key.logs.arn
  cloudwatch_logs_retention_in_days = 90
  description                       = "Deliver exact clean object versions to configured SFTP destinations"
  function_name                     = local.pattern_name
  handler                           = "handler.lambda_handler"
  ignore_source_code_hash           = true
  memory_size                       = 512
  role_name                         = local.pattern_name
  runtime                           = "python3.14"
  source_path                       = local.lambda_source_path
  hash_extra                        = "file-mover-${sha256(jsonencode(local.lambda_docker_additional_options))}"
  timeout                           = 900
  tracing_mode                      = "Active"
  vpc_subnet_ids                    = contains(["preproduction", "production"], local.environment) ? local.private_subnet_ids : [local.private_subnet_ids[0]]
  vpc_security_group_ids            = [module.security_group_lambda_file_mover.id]

  environment_variables = merge(local.lambda_environment_variables, {
    POWERTOOLS_SERVICE_NAME = local.pattern_name
  })

  event_source_mapping = {
    processing = {
      event_source_arn        = module.sqs_push_to_sftp.queue_arn
      enabled                 = true
      batch_size              = 1
      function_response_types = ["ReportBatchItemFailures"]
      scaling_config = {
        maximum_concurrency = 5
      }
    }
  }

  attach_policy_statements = true
  policy_statements = merge({
    consume_queue = {
      effect = "Allow"
      actions = [
        "sqs:ChangeMessageVisibility",
        "sqs:DeleteMessage",
        "sqs:GetQueueAttributes",
        "sqs:ReceiveMessage",
      ]
      resources = [module.sqs_push_to_sftp.queue_arn]
    }
    decrypt_queue = {
      effect    = "Allow"
      actions   = ["kms:Decrypt"]
      resources = [module.kms_push_to_sftp.key_arn]
    }
    publish_completion = {
      effect    = "Allow"
      actions   = ["events:PutEvents"]
      resources = [data.aws_cloudwatch_event_bus.file_transfer.arn]
    }
    use_idempotency_table = {
      effect    = "Allow"
      actions   = ["dynamodb:DeleteItem", "dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem"]
      resources = [module.dynamodb_idempotency.dynamodb_table_arn]
    }
    }, length(local.push_to_sftp_entries) == 0 ? {} : {
    read_dispatch_configuration = {
      effect    = "Allow"
      actions   = ["secretsmanager:GetSecretValue"]
      resources = [for secret_arn_prefix in values(local.push_to_sftp_secret_arn_prefixes) : "${secret_arn_prefix}??????"]
    }
    decrypt_dispatch_configuration = {
      effect    = "Allow"
      actions   = ["kms:Decrypt"]
      resources = [data.aws_kms_key.secrets.arn]
    }
    assume_delivery_roles = {
      effect    = "Allow"
      actions   = ["sts:AssumeRole"]
      resources = [for role in module.iam_role_delivery : role.arn]
    }
  })

  tags = local.tags
}

module "lambda_dlq_reporter" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/lambda/aws"
  version = "8.13.3"

  architectures                     = ["arm64"]
  attach_tracing_policy             = true
  build_in_docker                   = true
  docker_additional_options         = local.lambda_docker_additional_options
  cloudwatch_logs_kms_key_id        = data.aws_kms_key.logs.arn
  cloudwatch_logs_retention_in_days = 90
  description                       = "Report terminal push-to-sftp delivery outcomes from the three DLQs"
  function_name                     = "${local.pattern_name}-dlq"
  handler                           = "reporter_handler.lambda_handler"
  ignore_source_code_hash           = true
  memory_size                       = 256
  role_name                         = "${local.pattern_name}-dlq"
  runtime                           = "python3.14"
  source_path                       = local.lambda_source_path
  hash_extra                        = "dlq-reporter-${sha256(jsonencode(local.lambda_docker_additional_options))}"
  timeout                           = 60
  tracing_mode                      = "Active"

  environment_variables = merge(local.lambda_environment_variables, {
    DLQ_ARNS                = jsonencode(local.dlq_arns)
    POWERTOOLS_SERVICE_NAME = "${local.pattern_name}-dlq-reporter"
  })

  event_source_mapping = {
    for name, arn in local.dlq_arns : name => {
      event_source_arn        = arn
      enabled                 = true
      batch_size              = 10
      function_response_types = ["ReportBatchItemFailures"]
      scaling_config = {
        maximum_concurrency = 2
      }
    }
  }

  attach_policy_statements = true
  policy_statements = {
    consume_dlqs = {
      effect    = "Allow"
      actions   = ["sqs:ChangeMessageVisibility", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:ReceiveMessage"]
      resources = values(local.dlq_arns)
    }
    decrypt_dlqs = {
      effect    = "Allow"
      actions   = ["kms:Decrypt"]
      resources = [module.kms_push_to_sftp.key_arn]
    }
    terminal_outcomes = {
      effect    = "Allow"
      actions   = ["dynamodb:GetItem", "dynamodb:PutItem", "dynamodb:UpdateItem"]
      resources = [module.dynamodb_idempotency.dynamodb_table_arn]
    }
    publish_completion = {
      effect    = "Allow"
      actions   = ["events:PutEvents"]
      resources = [data.aws_cloudwatch_event_bus.file_transfer.arn]
    }
  }

  tags = local.tags
}