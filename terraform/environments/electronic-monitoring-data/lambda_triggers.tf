module "calculate_checksum_sqs" {
  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-data-bucket.bucket
  lambda_function_name = module.calculate_checksum.lambda_function_name
  bucket_prefix        = local.bucket_prefix
}

resource "aws_s3_bucket_notification" "data_bucket_triggers" {
  bucket = module.s3-data-bucket.bucket.id
  # queue {
  #   queue_arn     = module.calculate_checksum_sqs.sqs_queue.arn
  #   events        = ["s3:ObjectCreated:*"]
  #   filter_suffix = ".zip"
  # }
  # queue {
  #   queue_arn     = module.calculate_checksum_sqs.sqs_queue.arn
  #   events        = ["s3:ObjectCreated:*"]
  #   filter_suffix = ".bak"
  # }
  # queue {
  #   queue_arn     = module.calculate_checksum_sqs.sqs_queue.arn
  #   events        = ["s3:ObjectCreated:*"]
  #   filter_suffix = ".bacpac"
  # }
  # queue {
  #   queue_arn     = module.calculate_checksum_sqs.sqs_queue.arn
  #   events        = ["s3:ObjectCreated:*"]
  #   filter_suffix = ".csv"
  # }
  # queue {
  #   queue_arn     = module.calculate_checksum_sqs.sqs_queue.arn
  #   events        = ["s3:ObjectCreated:*"]
  #   filter_suffix = ".7z"
  # }
  queue {
    queue_arn     = module.copy_mdss_data_sqs.sqs_queue.arn
    events        = ["s3:ObjectCreated:*"]
    filter_suffix = ".jsonl"
    filter_prefix = "allied/mdss"
  }
  queue {
    queue_arn     = module.copy_gems_data_sqs.sqs_queue.arn
    events        = ["s3:ObjectCreated:*"]
    filter_suffix = ".jsonl"
    filter_prefix = "allied/gems"
  }
  queue {
    queue_arn     = module.fms_raw_file_formatter_sqs.sqs_queue.arn
    events        = ["s3:ObjectCreated:*"]
    filter_suffix = ".JSON"
    filter_prefix = "serco/fms"
  }
  queue {
    queue_arn     = module.load_historic_csv_sqs.sqs_queue.arn
    events        = ["s3:ObjectCreated:*"]
    filter_suffix = ".csv"
    filter_prefix = "g4s/lcm"
  }
  queue {
    queue_arn     = module.load_historic_csv_sqs.sqs_queue.arn
    events        = ["s3:ObjectCreated:*"]
    filter_suffix = ".csv"
    filter_prefix = "scram/alcohol_monitoring"
  }
}

module "fms_raw_file_formatter_sqs" {
  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-data-bucket.bucket
  lambda_function_name = module.fms_raw_file_formatter.lambda_function_name
  bucket_prefix        = local.bucket_prefix
}

module "copy_mdss_data_sqs" {
  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-data-bucket.bucket
  lambda_function_name = module.mdss_raw_file_stager.lambda_function_name
  bucket_prefix        = local.bucket_prefix
}

module "copy_gems_data_sqs" {
  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-data-bucket.bucket
  lambda_function_name = module.gems_raw_file_stager.lambda_function_name
  bucket_prefix        = local.bucket_prefix
}

module "virus_scan_file_sqs" {
  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-received-files-bucket.bucket
  lambda_function_name = module.virus_scan_file.lambda_function_name
  bucket_prefix        = local.bucket_prefix
  maximum_concurrency  = 1000
}

module "load_historic_csv_sqs" {
  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-data-bucket.bucket
  lambda_function_name = module.load_historic_csv.lambda_function_name
  bucket_prefix        = local.bucket_prefix
}

resource "aws_s3_bucket_notification" "virus_scan_file" {
  bucket = module.s3-received-files-bucket.bucket.id

  queue {
    queue_arn = module.virus_scan_file_sqs.sqs_queue.arn
    events    = ["s3:ObjectCreated:*"]
  }

  depends_on = [module.virus_scan_file_sqs]
}


# ----------------------------------------------
# Format Json data sqs queue
# ----------------------------------------------

resource "aws_sqs_queue" "format_fms_json_event_queue" {
  name                       = "format-fms-json-queue"
  visibility_timeout_seconds = 6 * 15 * 60 # 6 x longer than longest possible lambda
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.format_fms_json_event_dlq.arn
    maxReceiveCount     = 5
  })
  sqs_managed_sse_enabled = true
}

resource "aws_sqs_queue" "format_fms_json_event_dlq" {
  name                    = "format-fms-json-dlq"
  sqs_managed_sse_enabled = true
}

data "aws_iam_policy_document" "allow_lambda_to_write" {
  statement {
    sid    = "FormatFMSJsonPermissions"
    effect = "Allow"
    principals {
      type        = "Service"
      identifiers = ["lambda.amazonaws.com"]
    }
    actions = [
      "SQS:SendMessage"
    ]
    resources = [
      aws_sqs_queue.format_fms_json_event_queue.arn
    ]
    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = [module.fms_expected_file_processor.lambda_function_arn]
    }
    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_sqs_queue_policy" "allow_lambda_to_write" {
  queue_url = aws_sqs_queue.format_fms_json_event_queue.id
  policy    = data.aws_iam_policy_document.allow_lambda_to_write.json
}


resource "aws_lambda_event_source_mapping" "sqs_trigger" {
  event_source_arn = aws_sqs_queue.format_fms_json_event_queue.arn
  function_name    = module.fms_raw_file_formatter.lambda_function_name
  batch_size       = 10
  scaling_config {
    maximum_concurrency = 1000
  }
}





module "load_dms_output_event_queue" {
  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-dms-target-store-bucket.bucket
  lambda_function_name = module.load_dms_output.lambda_function_name
  bucket_prefix        = local.bucket_prefix
}

resource "aws_s3_bucket_notification" "load_dms_output_event" {
  bucket = module.s3-dms-target-store-bucket.bucket.id

  queue {
    queue_arn = module.load_dms_output_event_queue.sqs_queue.arn
    events    = ["s3:ObjectCreated:*"]
  }

  depends_on = [module.load_dms_output_event_queue]
}


# ----------------------------------------------
# Load data sqs queue
# ----------------------------------------------

module "load_mdss_event_queue" {
  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-raw-formatted-data-bucket.bucket
  lambda_function_name = module.load_mdss_lambda.lambda_function_name
  bucket_prefix        = local.bucket_prefix
  maximum_concurrency  = 100
  max_receive_count    = local.load_mdss_sqs_max_receive_count
}

module "load_gems_event_queue" {
  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-raw-formatted-data-bucket.bucket
  lambda_function_name = module.load_gems_lambda.lambda_function_name
  bucket_prefix        = local.bucket_prefix
  maximum_concurrency  = 100
  max_receive_count    = local.load_sqs_max_receive_count
}

module "load_fms_event_queue" {
  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-raw-formatted-data-bucket.bucket
  lambda_function_name = module.load_fms_lambda.lambda_function_name
  bucket_prefix        = local.bucket_prefix
  maximum_concurrency  = 100
  max_receive_count    = local.load_sqs_max_receive_count
}

module "fms_fan_out_event_queue" {
  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-raw-formatted-data-bucket.bucket
  lambda_function_name = module.fms_validation_rejection_fanout.lambda_function_name
  bucket_prefix        = local.bucket_prefix
  maximum_concurrency  = 100
  max_receive_count    = local.load_sqs_max_receive_count
}
# ----------------------------------------------
# Register Athena event queue
# Do not create the Register Athena trigger in production.
# ----------------------------------------------
module "register_athena_event_queue" {
  count = 1

  source               = "./modules/sqs_s3_lambda_trigger"
  bucket               = module.s3-raw-formatted-data-bucket.bucket
  lambda_function_name = module.register_athena[0].lambda_function_name
  bucket_prefix        = local.bucket_prefix
  maximum_concurrency  = 2
  max_receive_count    = local.load_sqs_max_receive_count
}

resource "aws_s3_bucket_notification" "load_mdss_event" {
  bucket = module.s3-raw-formatted-data-bucket.bucket.id

  queue {
    queue_arn     = module.load_mdss_event_queue.sqs_queue.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = "allied/mdss/"
    filter_suffix = ".jsonl"
  }

  queue {
    queue_arn     = module.load_gems_event_queue.sqs_queue.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = "allied/gems/"
    filter_suffix = ".jsonl"
  }

  queue {
    queue_arn     = module.load_fms_event_queue.sqs_queue.arn
    events        = ["s3:ObjectCreated:*"]
    filter_prefix = "serco/fms"
  }

  queue {
    queue_arn     = module.fms_fan_out_event_queue.sqs_queue.arn
    events        = ["s3:ObjectTagging:Put"]
    filter_prefix = "serco/fms/validation_rejected"
  }

  dynamic "queue" {
    for_each = {
      person_record = "person_record/"
      cemo          = "cemo/"
    }

    iterator = trigger

    content {
      queue_arn     = module.register_athena_event_queue[0].sqs_queue.arn
      events        = ["s3:ObjectCreated:*"]
      filter_prefix = trigger.value
    }
  }

  depends_on = [
    module.load_mdss_event_queue,
    module.load_fms_event_queue,
    module.register_athena_event_queue,
  ]
}

# ----------------------------------------------
# Clean up MDSS load queue
# ----------------------------------------------

resource "aws_sqs_queue" "clean_dlt_load_dlq" {
  name                    = "clean-dlt-load-dlq"
  sqs_managed_sse_enabled = true
}

resource "aws_sqs_queue" "clean_dlt_load_queue" {
  name                       = "clean-dlt-load-queue"
  visibility_timeout_seconds = 15 * 60
  message_retention_seconds  = 1209600 # 14 days
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.clean_dlt_load_dlq.arn
    maxReceiveCount     = 5
  })
  sqs_managed_sse_enabled = true
}

# ----------------------------------------------
# MDSS cleanup SQS to Lambda trigger
# ----------------------------------------------

resource "aws_lambda_event_source_mapping" "mdss_cleanup_sqs_trigger" {
  event_source_arn = aws_sqs_queue.clean_dlt_load_queue.arn
  function_name    = module.clean_after_dlt_load.lambda_function_name

  batch_size = 10

  scaling_config {
    maximum_concurrency = 100
  }
}

#-----------------------------------------------------------------------------------
# Schedule MDSS reconciler (every 5 minutes)
#-----------------------------------------------------------------------------------

resource "aws_cloudwatch_event_rule" "mdss_reconciler_schedule" {
  count               = 1
  name                = "mdss_reconciler_schedule"
  description         = "Runs mdss_reconciler on a schedule to backstop missed MDSS loads"
  schedule_expression = "rate(5 minutes)"
}

resource "aws_cloudwatch_event_target" "mdss_reconciler_target" {
  count = 1
  rule  = aws_cloudwatch_event_rule.mdss_reconciler_schedule[0].name
  arn   = module.mdss_load_redrive_controller[0].lambda_function_arn
}

resource "aws_lambda_permission" "mdss_reconciler_allow_eventbridge" {
  count         = 1
  statement_id  = "AllowExecutionFromEventBridgeMdssReconciler"
  action        = "lambda:InvokeFunction"
  function_name = module.mdss_load_redrive_controller[0].lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.mdss_reconciler_schedule[0].arn
}

#-----------------------------------------------------------------------------------
# Schedule MDSS received-files reconciler (every 5 minutes)
#-----------------------------------------------------------------------------------

resource "aws_cloudwatch_event_rule" "mdss_received_files_reconciler_schedule" {
  name                = "mdss_received_files_reconciler_schedule"
  description         = "Runs the MDSS received-files reconciler to backstop missed scan events"
  schedule_expression = "rate(5 minutes)"
}

resource "aws_cloudwatch_event_target" "mdss_received_files_reconciler_target" {
  rule = aws_cloudwatch_event_rule.mdss_received_files_reconciler_schedule.name
  arn  = module.mdss_received_files_reconciler.lambda_function_arn
}

resource "aws_lambda_permission" "mdss_received_files_reconciler_eventbridge" {
  statement_id  = "AllowExecutionFromEventBridgeMdssReceivedFilesReconciler"
  action        = "lambda:InvokeFunction"
  function_name = module.mdss_received_files_reconciler.lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.mdss_received_files_reconciler_schedule.arn
}

#-----------------------------------------------------------------------------------
# Create p1 exports
#-----------------------------------------------------------------------------------

resource "aws_cloudwatch_event_rule" "schedule_p1_creation" {
  name        = "create-p1-export"
  description = "Trigger the creation of P1 data export."

  schedule_expression = "cron(0 7 * * ? *)"
}

resource "aws_cloudwatch_event_target" "schedule_p1_creation_target" {
  rule = aws_cloudwatch_event_rule.schedule_p1_creation.name
  arn  = aws_sqs_queue.p1_creation_queue.arn
}

resource "aws_sqs_queue" "p1_creation_queue_dlq" {
  name                    = "p1-creation-queue-dlq"
  sqs_managed_sse_enabled = true
}

resource "aws_sqs_queue" "p1_creation_queue" {
  name                       = "p1-creation-queue"
  visibility_timeout_seconds = 15 * 60
  message_retention_seconds  = 1209600 # 14 days
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.p1_creation_queue_dlq.arn
    maxReceiveCount     = 2
  })
  sqs_managed_sse_enabled = true
}

data "aws_iam_policy_document" "p1_create_export" {
  statement {
    sid    = "SendMessagesToTriggerP1Export"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.p1_creation_queue.arn]

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.schedule_p1_creation.arn]
    }
  }
}

resource "aws_sqs_queue_policy" "p1_creation_policy" {
  queue_url = aws_sqs_queue.p1_creation_queue.id
  policy    = data.aws_iam_policy_document.p1_create_export.json
}


resource "aws_lambda_event_source_mapping" "p1_creation_trigger" {
  event_source_arn = aws_sqs_queue.p1_creation_queue.arn
  function_name    = module.create_p1_export.lambda_function_name

  batch_size = 2

  scaling_config {
    maximum_concurrency = 2
  }
}


#-----------------------------------------------------------------------------------
# Schedule merge load lambda
#-----------------------------------------------------------------------------------

resource "aws_cloudwatch_event_rule" "merge_load_schedule" {
  count               = 1
  name                = "merge_load_schedule"
  description         = "Runs merge_load Lambdas for MDSS tables on a schedule"
  schedule_expression = "rate(3 minutes)"
}

# target mdss_staged_event
resource "aws_cloudwatch_event_target" "merge_mdss_staged_event" {
  count = 1
  rule  = aws_cloudwatch_event_rule.merge_load_schedule[0].name
  arn   = module.merge_mdss_staged_event[0].lambda_function_arn
}

resource "aws_lambda_permission" "allow_eventbridge_merge_mdss_staged_event" {
  count         = 1
  statement_id  = "AllowExecutionFromEventBridgeStagedMdssStaged"
  action        = "lambda:InvokeFunction"
  function_name = module.merge_mdss_staged_event[0].lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.merge_load_schedule[0].arn
}

# target mdss_staged_position
resource "aws_cloudwatch_event_target" "merge_mdss_staged_position" {
  count = 1
  rule  = aws_cloudwatch_event_rule.merge_load_schedule[0].name
  arn   = module.merge_mdss_staged_position[0].lambda_function_arn
}

resource "aws_lambda_permission" "allow_eventbridge_merge_mdss_staged_position" {
  count         = 1
  statement_id  = "AllowExecutionFromEventBridgeStagedMdssStaged"
  action        = "lambda:InvokeFunction"
  function_name = module.merge_mdss_staged_position[0].lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.merge_load_schedule[0].arn
}

# target merge_ac_position
resource "aws_cloudwatch_event_target" "merge_ac_position" {
  count = 1
  rule  = aws_cloudwatch_event_rule.merge_load_schedule[0].name
  arn   = module.merge_ac_position[0].lambda_function_arn
}

resource "aws_lambda_permission" "allow_eventbridge_acquisitive_crime_position" {
  count         = 1
  statement_id  = "AllowExecutionFromEventBridgeAcquisitiveCrimePosition"
  action        = "lambda:InvokeFunction"
  function_name = module.merge_ac_position[0].lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.merge_load_schedule[0].arn
}

# target merge_emdi_position through a single FIFO writer queue
resource "aws_sqs_queue" "merge_emdi_position_dlq" {
  name = "merge_emdi_position-dlq.fifo"

  fifo_queue                  = true
  content_based_deduplication = true
  message_retention_seconds   = 1209600
  sqs_managed_sse_enabled     = true
}

resource "aws_sqs_queue" "merge_emdi_position" {
  name = "merge_emdi_position.fifo"

  fifo_queue                  = true
  content_based_deduplication = true
  visibility_timeout_seconds  = 5400
  message_retention_seconds   = 1209600
  sqs_managed_sse_enabled     = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.merge_emdi_position_dlq.arn
    maxReceiveCount     = 5
  })
}

resource "aws_sqs_queue_redrive_allow_policy" "merge_emdi_position" {
  queue_url = aws_sqs_queue.merge_emdi_position_dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns = [
      aws_sqs_queue.merge_emdi_position.arn,
    ]
  })
}

data "aws_iam_policy_document" "merge_emdi_position_eventbridge" {
  statement {
    sid    = "SendScheduledEmdiMerge"
    effect = "Allow"

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    actions   = ["sqs:SendMessage"]
    resources = [aws_sqs_queue.merge_emdi_position.arn]

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.merge_load_schedule[0].arn]
    }
  }
}

resource "aws_sqs_queue_policy" "merge_emdi_position" {
  queue_url = aws_sqs_queue.merge_emdi_position.id
  policy    = data.aws_iam_policy_document.merge_emdi_position_eventbridge.json
}

resource "aws_cloudwatch_event_target" "merge_emdi_position" {
  count = 1
  rule  = aws_cloudwatch_event_rule.merge_load_schedule[0].name
  arn   = aws_sqs_queue.merge_emdi_position.arn

  sqs_target {
    message_group_id = "EMDI_POSITION"
  }

  depends_on = [
    aws_sqs_queue_policy.merge_emdi_position,
  ]
}

resource "aws_lambda_event_source_mapping" "merge_emdi_position" {
  event_source_arn = aws_sqs_queue.merge_emdi_position.arn
  function_name    = module.merge_emdi_position[0].lambda_function_name
  batch_size       = 1

  depends_on = [
    aws_iam_role_policy_attachment.merge_load_emdi_queue_attach,
  ]
}

# Keep scheduled AC merge events from building an async backlog.
resource "aws_lambda_function_event_invoke_config" "merge_ac_position" {
  function_name                = module.merge_ac_position[0].lambda_function_name
  maximum_event_age_in_seconds = 300
  maximum_retry_attempts       = 2
}


# ------------------------------------------------------------------------------
# AC readiness health API
# ------------------------------------------------------------------------------

resource "aws_lambda_permission" "ac_readiness_health_api_gateway" {
  statement_id  = "AllowAPIGatewayInvokeAcReadinessHealth"
  action        = "lambda:InvokeFunction"
  function_name = module.ac_readiness_health.lambda_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn = "${aws_api_gateway_rest_api.ops_api.execution_arn}/*/GET/health/acquisitive_crime"
}

# --------------------------------------------------------
# update_p1_export
# --------------------------------------------------------

resource "aws_lambda_permission" "update_p1_export_api_gw" {
  count         = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  statement_id  = "AllowAPIGatewayInvokeUpdateP1Export"
  action        = "lambda:InvokeFunction"
  function_name = module.update_p1_export[0].lambda_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.update_p1_export[0].execution_arn}/*/*"
}

# ------------------------------------------------------------------------------
# GitHub Project webhook
# ------------------------------------------------------------------------------

resource "aws_lambda_permission" "live_feed_github_webhook" {
  statement_id  = "AllowGitHubWebhookApiGateway"
  action        = "lambda:InvokeFunction"
  function_name = module.live_feed_incident_manager.lambda_function_name
  principal     = "apigateway.amazonaws.com"

  source_arn = "${aws_apigatewayv2_api.live_feed_github_webhook.execution_arn}/*/POST/github/project-status"
}

# ------------------------------------------------------------------------------
# Live-feed incident event queue
# ------------------------------------------------------------------------------

resource "aws_sqs_queue" "live_feed_incident_events_dlq" {
  name = "live-feed-incident-events-dlq"

  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = true
}

resource "aws_sqs_queue" "live_feed_incident_events" {
  name = "live-feed-incident-events"

  visibility_timeout_seconds = 365
  message_retention_seconds  = 1209600
  sqs_managed_sse_enabled    = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.live_feed_incident_events_dlq.arn
    maxReceiveCount     = 5
  })
}

resource "aws_sqs_queue_redrive_allow_policy" "live_feed_incident_events" {
  queue_url = aws_sqs_queue.live_feed_incident_events_dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns = [
      aws_sqs_queue.live_feed_incident_events.arn,
    ]
  })
}

resource "aws_lambda_event_source_mapping" "live_feed_incident_events" {
  event_source_arn = aws_sqs_queue.live_feed_incident_events.arn
  function_name    = module.live_feed_incident_manager.lambda_function_name

  batch_size                         = 10
  maximum_batching_window_in_seconds = 5

  function_response_types = [
    "ReportBatchItemFailures",
  ]

  scaling_config {
    maximum_concurrency = 2
  }

  depends_on = [
    aws_iam_role_policy_attachment.live_feed_incident_manager_attach,
  ]
}

# ------------------------------------------------------------------------------
# CloudWatch alarm confirmation queue
# Delay human notifications while CloudWatch confirms the alarm is persistent.
# ------------------------------------------------------------------------------

resource "aws_sqs_queue" "cloudwatch_alarm_debounce_dlq" {
  name                      = "cloudwatch-alarm-debounce-dlq"
  message_retention_seconds = 1209600
  sqs_managed_sse_enabled   = true
}

resource "aws_sqs_queue" "cloudwatch_alarm_debounce" {
  name                       = "cloudwatch-alarm-debounce"
  visibility_timeout_seconds = 365
  message_retention_seconds  = 86400
  sqs_managed_sse_enabled    = true

  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.cloudwatch_alarm_debounce_dlq.arn
    maxReceiveCount     = 5
  })
}

resource "aws_sqs_queue_redrive_allow_policy" "cloudwatch_alarm_debounce" {
  queue_url = aws_sqs_queue.cloudwatch_alarm_debounce_dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns = [
      aws_sqs_queue.cloudwatch_alarm_debounce.arn,
    ]
  })
}

resource "aws_lambda_event_source_mapping" "cloudwatch_alarm_debounce" {
  event_source_arn = aws_sqs_queue.cloudwatch_alarm_debounce.arn
  function_name    = module.cloudwatch_alarm_threader.lambda_function_name
  batch_size       = 1

  depends_on = [
    aws_iam_role_policy_attachment.cloudwatch_alarm_threader_attach,
  ]
}

#-----------------------------------------------------------------------------------
# FMS validation reporter schedules
#-----------------------------------------------------------------------------------

resource "aws_scheduler_schedule" "fms_validation_reporter_primary" {
  name        = "fms_validation_reporter_0830"
  description = "Runs the FMS validation reporter daily at 08:30 Europe/London"

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression          = "cron(30 8 * * ? *)"
  schedule_expression_timezone = "Europe/London"

  target {
    arn      = module.fms_validation_reporter.lambda_function_arn
    role_arn = aws_iam_role.fms_validation_reporter_scheduler.arn

    input = jsonencode({
      run_type = "primary"
    })
  }
}

resource "aws_scheduler_schedule" "fms_validation_reporter_catch_up" {
  name        = "fms_validation_reporter_0930"
  description = "Runs the FMS validation reporter daily at 09:30 Europe/London"

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression          = "cron(30 9 * * ? *)"
  schedule_expression_timezone = "Europe/London"

  target {
    arn      = module.fms_validation_reporter.lambda_function_arn
    role_arn = aws_iam_role.fms_validation_reporter_scheduler.arn

    input = jsonencode({
      run_type = "catch_up"
    })
  }
}

#-----------------------------------------------------------------------------------
# Live feed specials remediation schedules
# Automated cleanup runs only where downstream specials are excluded.
#-----------------------------------------------------------------------------------

resource "aws_cloudwatch_event_rule" "specials_remediation_schedule" {
  for_each = local.specials_remediation_active_consumers

  name = (
    "live_feed_specials_remediation_${each.key}_schedule"
  )

  description = (
    "Checks ${each.value.consumer} position for downstream specials"
  )

  schedule_expression = each.value.schedule_expression
}

resource "aws_cloudwatch_event_target" "specials_remediation" {
  for_each = local.specials_remediation_active_consumers

  rule = aws_cloudwatch_event_rule.specials_remediation_schedule[
    each.key
  ].name

  arn = module.live_feed_specials_remediator.lambda_function_arn

  input = jsonencode({
    consumer = each.value.consumer
  })
}

resource "aws_lambda_permission" "allow_eventbridge_specials_remediation" {
  for_each = local.specials_remediation_active_consumers

  statement_id = format(
    "AllowExecutionFromEventBridgeSpecialsRemediation%s",
    title(each.key),
  )

  action = "lambda:InvokeFunction"

  function_name = (
    module.live_feed_specials_remediator.lambda_function_name
  )

  principal = "events.amazonaws.com"

  source_arn = aws_cloudwatch_event_rule.specials_remediation_schedule[
    each.key
  ].arn
}

# ------------------------------------------------------------------------------
# AC morning readiness
# Track CADT completion and evaluate readiness every five minutes each morning.
# ------------------------------------------------------------------------------

resource "aws_cloudwatch_event_rule" "ac_readiness_cadt_completion" {
  count = (
    local.is-preproduction || local.is-production ? 1 : 0
  )

  name = "ac_readiness_cadt_completion"

  description = (
    "Records successful or failed CADT completion for AC morning readiness"
  )

  event_pattern = jsonencode({
    source        = ["aws.ecs"]
    "detail-type" = ["ECS Task State Change"]

    detail = {
      clusterArn = [aws_ecs_cluster.cadt.arn]
      lastStatus = ["STOPPED"]
      taskDefinitionArn = [
        {
          prefix = (
            "arn:aws:ecs:${data.aws_region.current.name}:${local.env_account_id}:task-definition/${aws_ecs_task_definition.create_a_derived_table.family}:"
          )
        },
      ]
    }
  })
}

resource "aws_cloudwatch_event_target" "ac_readiness_cadt_completion" {
  count = (
    local.is-preproduction || local.is-production ? 1 : 0
  )

  rule = aws_cloudwatch_event_rule.ac_readiness_cadt_completion[0].name
  arn  = module.merge_redrive_planner.lambda_function_arn

  input_transformer {
    input_paths = {
      task_arn = "$.detail.taskArn"
    }

    input_template = <<-EOT
      {"action":"record_cadt_completion","task_arn":<task_arn>}
    EOT
  }
}

resource "aws_lambda_permission" "allow_eventbridge_ac_readiness_cadt_completion" {
  count = (
    local.is-preproduction || local.is-production ? 1 : 0
  )

  statement_id  = "AllowEventBridgeAcReadinessCadtCompletion"
  action        = "lambda:InvokeFunction"
  function_name = module.merge_redrive_planner.lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.ac_readiness_cadt_completion[0].arn
}

resource "aws_scheduler_schedule" "ac_morning_readiness" {
  count = (
    local.is-preproduction || local.is-production ? 1 : 0
  )

  name = "ac_morning_readiness"

  description = (
    "Checks AC morning readiness every five minutes from 03:00 to 11:55"
  )

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression          = "cron(0/5 3-11 * * ? *)"
  schedule_expression_timezone = "Europe/London"

  target {
    arn      = module.merge_redrive_planner.lambda_function_arn
    role_arn = aws_iam_role.downstream_reconciliation_scheduler[0].arn

    input = jsonencode({
      action = "run_ac_morning_readiness"
    })
  }

  depends_on = [
    aws_iam_role_policy_attachment.merge_redrive_planner,
  ]
}

# ------------------------------------------------------------------------------
# Rolling downstream position reconciliation
# Run each consumer every four hours through its existing merge orchestration.
# ------------------------------------------------------------------------------

locals {
  downstream_reconciliation_rolling_schedules = tomap({
    staged = {
      consumer            = "STAGED"
      schedule_expression = "cron(0 0/4 * * ? *)"
      state_machine_arn   = module.merge_into_mdss_staged_position.arn
    }
    ac = {
      consumer            = "AC"
      schedule_expression = "cron(10 0/4 * * ? *)"
      state_machine_arn   = module.merge_into_mdss_ac_position.arn
    }
    emdi = {
      consumer            = "EMDI"
      schedule_expression = "cron(20 0/4 * * ? *)"
      state_machine_arn   = module.merge_into_emdi_position.arn
    }
  })
}

resource "aws_scheduler_schedule" "downstream_reconciliation_rolling" {
  for_each = (
    local.is-preproduction || local.is-production
    ? local.downstream_reconciliation_rolling_schedules
    : tomap({})
  )

  name = "downstream_reconciliation_${each.key}_rolling"

  description = "Runs ${each.value.consumer} downstream position reconciliation every 4 hours"

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression = each.value.schedule_expression

  target {
    arn      = each.value.state_machine_arn
    role_arn = aws_iam_role.downstream_reconciliation_scheduler[0].arn

    input = jsonencode({
      mode = "rolling"
    })
  }

  depends_on = [
    aws_lakeformation_permissions.merge_redrive_planner_database_access,
    aws_lakeformation_permissions.merge_redrive_planner_table_access,
    aws_iam_role_policy_attachment.merge_redrive_planner,
  ]
}

# ------------------------------------------------------------------------------
# Downstream reconciliation Lake Formation permission repair
# Temporarily reapply grants on a schedule until CADT runs through ECS.
# ------------------------------------------------------------------------------

locals {
  downstream_reconciliation_lf_grants = [
    {
      database             = "acquisitive_crime${local.dbt_suffix}"
      principal_arn        = aws_iam_role.merge_redrive_planner.arn
      database_permissions = ["DESCRIBE"]
      tables = [
        "position",
        "device_activations",
      ]
      table_permissions = [
        "SELECT",
        "DESCRIBE",
      ]
    },
    {
      database             = "data_insights${local.dbt_suffix}"
      principal_arn        = aws_iam_role.merge_redrive_planner.arn
      database_permissions = ["DESCRIBE"]
      tables = [
        "position",
        "device_activations",
      ]
      table_permissions = [
        "SELECT",
        "DESCRIBE",
      ]
    },
  ]
}

resource "aws_scheduler_schedule" "downstream_reconciliation_lf_permissions" {
  count = (
    local.is-preproduction || local.is-production ? 1 : 0
  )

  name = "downstream_reconciliation_lf_permissions"

  description = (
    "Temporarily reapplies reconciliation Lake Formation permissions each morning"
  )

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression          = "cron(0/15 6-7 * * ? *)"
  schedule_expression_timezone = "Europe/London"

  target {
    arn      = module.lake_formation_permission_granter.lambda_function_arn
    role_arn = aws_iam_role.downstream_reconciliation_scheduler[0].arn

    input = jsonencode({
      fail_on_missing = false
      grants          = local.downstream_reconciliation_lf_grants
    })
  }

  depends_on = [
    aws_lakeformation_data_lake_settings.settings,
  ]
}

# ------------------------------------------------------------------------------
# Historical assurance audit
# Trigger at midnight and let the planner defer around higher-priority workloads.
# ------------------------------------------------------------------------------

resource "aws_scheduler_schedule" "downstream_reconciliation_audit" {
  count = (
    local.is-preproduction || local.is-production ? 1 : 0
  )

  name = "downstream_reconciliation_audit_midnight"

  description = (
    "Starts the downstream historical assurance audit at midnight"
  )

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression          = "cron(0 0 * * ? *)"
  schedule_expression_timezone = "Europe/London"

  target {
    arn      = module.merge_redrive_planner.lambda_function_arn
    role_arn = aws_iam_role.downstream_reconciliation_scheduler[0].arn

    input = jsonencode({
      action = "launch_historical_audit"
    })
  }

  depends_on = [
    aws_iam_role_policy_attachment.merge_redrive_planner,
    module.downstream_reconciliation_audit,
  ]
}

# ------------------------------------------------------------------------------
# Downstream reconciliation status publisher
# Refresh low-cost operational metrics without running Athena queries.
# ------------------------------------------------------------------------------

resource "aws_scheduler_schedule" "downstream_reconciliation_status" {
  count = (
    local.is-preproduction || local.is-production ? 1 : 0
  )

  name = "downstream_reconciliation_status"

  description = (
    "Publishes current downstream reconciliation status every five minutes"
  )

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression = "rate(5 minutes)"

  target {
    arn      = module.merge_redrive_planner.lambda_function_arn
    role_arn = aws_iam_role.downstream_reconciliation_scheduler[0].arn

    input = jsonencode({
      action = "publish_reconciliation_status"
    })
  }

  depends_on = [
    aws_iam_role_policy_attachment.merge_redrive_planner,
  ]
}


# ------------------------------------------------------------------------------
# Rota channel notifier schedule
# ------------------------------------------------------------------------------

resource "aws_iam_role" "rota_channel_notifier_scheduler" {
  count = local.is-production ? 1 : 0

  name = "rota_channel_notifier_scheduler_role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "scheduler.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy" "rota_channel_notifier_scheduler_invoke" {
  count = local.is-production ? 1 : 0

  name = "rota_channel_notifier_scheduler_invoke_policy"
  role = aws_iam_role.rota_channel_notifier_scheduler[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["lambda:InvokeFunction"]
        Resource = [module.rota_channel_notifier.lambda_function_arn]
      }
    ]
  })
}

resource "aws_scheduler_schedule" "rota_channel_notifier" {
  count = local.is-production ? 1 : 0

  name        = "rota_channel_notifier_0830"
  description = "Runs the rota channel notifier at 08:30 on weekdays"

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression          = "cron(30 8 ? * MON-FRI *)"
  schedule_expression_timezone = "Europe/London"

  target {
    arn      = module.rota_channel_notifier.lambda_function_arn
    role_arn = aws_iam_role.rota_channel_notifier_scheduler[0].arn
  }
}


#-----------------------------------------------------------------------------------
# Trigger DLT Iceberg Maintenance
# Runs sequential OPTIMIZE and VACUUM on dlt Iceberg load tables.
#-----------------------------------------------------------------------------------

resource "aws_cloudwatch_event_rule" "dlt_iceberg_maintenance" {
  name        = "dlt-iceberg-maintenance"
  description = "Run sequential OPTIMIZE and VACUUM on dlt Iceberg load tables."
  # Keep scheduled starts further apart than the state machine's 3000-second timeout.
  schedule_expression = "rate(1 hour)"
}

resource "aws_cloudwatch_event_target" "dlt_iceberg_maintenance" {
  rule      = aws_cloudwatch_event_rule.dlt_iceberg_maintenance.name
  target_id = "dlt-iceberg-maintenance"
  arn       = module.dlt_iceberg_maintenance.arn
  role_arn  = aws_iam_role.dlt_iceberg_maintenance_events.arn
  input     = jsonencode({})

  retry_policy {
    maximum_event_age_in_seconds = 300
    maximum_retry_attempts       = 2
  }

  depends_on = [aws_iam_role_policy.dlt_iceberg_maintenance_start]
}

# daily trigger for cadt

module "daily_cadt_eventbridge" {
  source = "terraform-aws-modules/eventbridge/aws"

  create_bus = false

  rules = {
    trigger_cadt = {
      description         = "Every morning at 3am"
      schedule_expression = "cron(0 3 * * ? *)"
    }
  }

  targets = {
    trigger_cadt = [
      {
        name  = "trigger-cadt-lambda"
        arn   = module.trigger_cadt_daily_run.lambda_function_arn
        input = jsonencode({ "job" : "cron-by-rate" })
      }
    ]
  }
}

resource "aws_lambda_permission" "allow_cadt_trigger_eventbridge" {
  statement_id  = "AllowcadtExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = module.trigger_cadt_daily_run.lambda_function_arn
  principal     = "events.amazonaws.com"
  source_arn    = module.daily_cadt_eventbridge.eventbridge_rule_arns.trigger_cadt
}


# daily trigger for count files

module "count_files_eventbridge" {
  for_each = tomap({"serco_fms": {"supplier": "serco", "feed": "fms"}, "allied_mdss": {"supplier": "allied", "feed": "mdss"},})
  source = "terraform-aws-modules/eventbridge/aws"

  create_bus = false

  rules = {
    trigger_file_count = {
      description         = "Every morning at 6am"
      schedule_expression = "cron(0 6 * * ? *)"
    }
  }
  role_name = "${each.value.supplier}${each.value.feed}EventbridgeRole"

  targets = {
    trigger_file_count = [
      {
        name  = "count-daily-files-lambda"
        arn   = module.count_daily_files.lambda_function_arn
        input = jsonencode({
          "job"     : "cron-by-rate",
          "supplier": each.value.supplier
          "feed": each.value.feed
        })
      }
    ]
  }
}

resource "aws_lambda_permission" "count_daily_files_eventbridge_serco" {
  statement_id  = "AllowSercoFMSCountExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = module.count_daily_files.lambda_function_arn
  principal     = "events.amazonaws.com"
  source_arn = module.count_files_eventbridge["serco_fms"].eventbridge_rule_arns.trigger_file_count
}

resource "aws_lambda_permission" "count_daily_files_eventbridge_allied" {
  statement_id  = "AllowAlliedMDSSCountExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = module.count_daily_files.lambda_function_arn
  principal     = "events.amazonaws.com"
  source_arn = module.count_files_eventbridge["allied_mdss"].eventbridge_rule_arns.trigger_file_count
}
