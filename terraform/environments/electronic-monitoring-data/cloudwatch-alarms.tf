locals {
  sqs_dlq_alarm_queues = {
    load_mdss_dlq = {
      queue_name        = module.load_mdss_event_queue.sqs_dlq.name
      alarm_name        = "load_mdss_dlq_has_messages"
      alarm_description = "Triggered when Load MDSS DLQ contains messages"
    }

    clean_dlt_dlq = {
      queue_name        = aws_sqs_queue.clean_dlt_load_dlq.name
      alarm_name        = "clean_dlt_dlq_has_messages"
      alarm_description = "Triggered when cleanup dlt DLQ receives failures"
    }

    load_fms_dlq = {
      queue_name = module.load_fms_event_queue.sqs_dlq.name
    }

    process_landing_bucket_files_fms_general_dlq = {
      queue_name = local.live_feed_dlq_names.process_landing_bucket_files_fms_general
    }

    process_landing_bucket_files_fms_ho_dlq = {
      queue_name = local.live_feed_dlq_names.process_landing_bucket_files_fms_ho
    }

    process_landing_bucket_files_fms_specials_dlq = {
      queue_name = local.live_feed_dlq_names.process_landing_bucket_files_fms_specials
    }

    process_landing_bucket_files_mdss_general_dlq = {
      queue_name = local.live_feed_dlq_names.process_landing_bucket_files_mdss_general
    }

    process_landing_bucket_files_mdss_ho_dlq = {
      queue_name = local.live_feed_dlq_names.process_landing_bucket_files_mdss_ho
    }

    process_landing_bucket_files_mdss_specials_dlq = {
      queue_name = local.live_feed_dlq_names.process_landing_bucket_files_mdss_specials
    }

    process_landing_bucket_files_gems_general_dlq = {
      queue_name = local.live_feed_dlq_names.process_landing_bucket_files_gems_general
    }

    scan_dlq = {
      queue_name = local.live_feed_dlq_names.scan
    }

    process_fms_metadata_dlq = {
      queue_name = local.live_feed_dlq_names.process_fms_metadata
    }

    format_fms_json_dlq = {
      queue_name = aws_sqs_queue.format_fms_json_event_dlq.name
    }

    push_data_export_to_p1_dlq = {
      queue_name = local.live_feed_dlq_names.push_data_export_to_p1
    }
  }

  merge_lambdas = {
    staged_position = {
      lambda_name = module.merge_mdss_staged_position[0].lambda_function_name
      threshold   = local.is-production || local.is-preproduction ? 20000000000 : 1000000000
    }

    staged_event = {
      lambda_name = module.merge_mdss_staged_event[0].lambda_function_name
      threshold   = local.is-production || local.is-preproduction ? 20000000000 : 1000000000
    }

    ac_position = {
      lambda_name = module.merge_ac_position[0].lambda_function_name
      threshold   = local.is-production || local.is-preproduction ? 20000000000 : 1000000000
    }

    emdi_position = {
      lambda_name    = module.merge_emdi_position[0].lambda_function_name
      dlq_queue_name = aws_sqs_queue.merge_emdi_position_dlq.name
      threshold      = local.is-production || local.is-preproduction ? 20000000000 : 1000000000
    }
  }
}

resource "aws_cloudwatch_metric_alarm" "sqs_dlq_has_messages" {
  for_each = local.sqs_dlq_alarm_queues

  alarm_name = try(
    each.value.alarm_name,
    "${replace(each.value.queue_name, "-", "_")}_has_messages"
  )

  alarm_description = try(
    each.value.alarm_description,
    "Triggered when ${each.value.queue_name} contains messages"
  )

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  # Use EventBridge -> cloudwatch_alarm_threader -> SNS custom notifications.
  # Disable direct alarm actions to avoid duplicate Slack messages.
  actions_enabled = false

  metric_query {
    id          = "visible"
    return_data = false

    metric {
      metric_name = "ApproximateNumberOfMessagesVisible"
      namespace   = "AWS/SQS"
      period      = 60
      stat        = "Sum"

      dimensions = {
        QueueName = each.value.queue_name
      }
    }
  }

  metric_query {
    id          = "not_visible"
    return_data = false

    metric {
      metric_name = "ApproximateNumberOfMessagesNotVisible"
      namespace   = "AWS/SQS"
      period      = 60
      stat        = "Sum"

      dimensions = {
        QueueName = each.value.queue_name
      }
    }
  }

  metric_query {
    id          = "total_messages"
    expression  = "visible + not_visible"
    label       = "Messages visible or in flight"
    return_data = true
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "fms_audit_write_failed" {
  alarm_name        = "fms_audit_write_failed"
  alarm_description = "Triggered when load_fms cannot write FMS validation audit data"

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  # Use EventBridge -> cloudwatch_alarm_threader -> SNS custom notifications.
  # Disable direct alarm actions to avoid duplicate Slack messages.
  actions_enabled = false

  metric_name = "FmsAuditWriteFailedCount"
  namespace   = "EMDS/FMS"
  period      = 300
  statistic   = "Sum"

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "mdss_reconciler_errors_alarm" {
  count               = 1
  alarm_name          = "mdss_reconciler_errors"
  alarm_description   = "Triggered when the mdss_reconciler Lambda records errors"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "Errors"
  namespace   = "AWS/Lambda"
  period      = 60
  statistic   = "Sum"

  dimensions = {
    FunctionName = module.mdss_load_redrive_controller[0].lambda_function_name
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "mdss_received_files_reconciler_errors" {
  alarm_name        = "mdss_received_files_reconciler_errors"
  alarm_description = "Triggered when the MDSS received-files reconciler records errors"

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "Errors"
  namespace   = "AWS/Lambda"
  period      = 60
  statistic   = "Sum"

  dimensions = {
    FunctionName = module.mdss_received_files_reconciler.lambda_function_name
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "mdss_received_files_reconcile_exhausted" {
  alarm_name        = "mdss_received_files_reconcile_exhausted"
  alarm_description = "Triggered when stale MDSS received files reach the automatic redrive limit"

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "MdssReceivedReconcilerSkippedMaxRedrivesCount"
  namespace   = "EMDS/MDSS"
  period      = 300
  statistic   = "Maximum"

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "glue_database_count_high" {
  alarm_name          = "glue_database_count_high"
  alarm_description   = "Triggered when Glue database count is above 8000 (approaching 10k limit)"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 8000
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "GlueDatabaseCount"
  namespace   = "EMDS/Glue"
  period      = 300
  statistic   = "Maximum"

  dimensions = {
    Environment = local.environment_shorthand
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn
  ]
}

# ------------------------------------------------------------------------------
# Merge Lambdas
# ------------------------------------------------------------------------------

resource "aws_cloudwatch_metric_alarm" "merge_lambda_dlq_has_messages" {
  for_each = local.merge_lambdas

  alarm_name          = "${each.key}_dlq_messages"
  alarm_description   = "Checks messages in the DLQ every 15 mins"
  comparison_operator = "GreaterThanThreshold"
  threshold           = 0
  period              = 900
  statistic           = "Maximum"
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "ApproximateNumberOfMessagesVisible"
  namespace   = "AWS/SQS"

  dimensions = {
    QueueName = try(
      each.value.dlq_queue_name,
      "${each.value.lambda_name}-dlq"
    )
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "merge_lambdas_queries_failing" {
  for_each = local.merge_lambdas

  alarm_name          = "${each.key}_queries_failing"
  alarm_description   = "Detects 3 failed queries within 15 minutes."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 3
  period              = 900
  statistic           = "Sum"
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "FailedQueries"
  namespace   = "EM/MergeLambdas"

  dimensions = {
    FunctionName = each.value.lambda_name
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "merge_lambdas_excessive_scanning" {
  for_each = local.merge_lambdas

  alarm_name          = "${each.key}_excessive_scanning"
  alarm_description   = "Detects when average scan across an hour is excessive."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = each.value.threshold
  unit                = "Bytes"
  period              = 3600
  statistic           = "Average"
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "DataScanned"
  namespace   = "EM/MergeLambdas"

  dimensions = {
    FunctionName = each.value.lambda_name
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "merge_lambdas_slow_execution" {
  for_each = local.merge_lambdas

  alarm_name          = "${each.key}_slow_execution"
  alarm_description   = "Detects a slow maximum runtime."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 120000
  unit                = "Milliseconds"
  period              = 180
  statistic           = "Maximum"
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "TotalExecutionTime"
  namespace   = "EM/MergeLambdas"

  dimensions = {
    FunctionName = each.value.lambda_name
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn
  ]
}

resource "aws_cloudwatch_metric_alarm" "merge_lambdas_long_queue" {
  for_each = local.merge_lambdas

  alarm_name          = "${each.key}_long_queue"
  alarm_description   = "Detects when average queue time over 15 minutes is slow."
  comparison_operator = "GreaterThanOrEqualToThreshold"
  threshold           = 60000
  unit                = "Milliseconds"
  period              = 900
  statistic           = "Average"
  evaluation_periods  = 1
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "QueryQueueTime"
  namespace   = "EM/MergeLambdas"

  dimensions = {
    FunctionName = each.value.lambda_name
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn
  ]
}

# ------------------------------------------------------------------------------
# Live-feed incident automation DLQ alarm
#
# This alarm publishes directly to the alerts topic. It is deliberately not
# included in local.sqs_dlq_alarm_queues because failures in incident automation
# must not recursively create another automated incident.
# ------------------------------------------------------------------------------

resource "aws_cloudwatch_metric_alarm" "live_feed_incident_events_dlq" {
  alarm_name = "live_feed_incident_events_dlq_has_messages"

  alarm_description = (
    "Triggered when live-feed incident automation messages reach its DLQ"
  )

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  actions_enabled = true

  metric_name = "ApproximateNumberOfMessagesVisible"
  namespace   = "AWS/SQS"
  period      = 60
  statistic   = "Maximum"

  dimensions = {
    QueueName = aws_sqs_queue.live_feed_incident_events_dlq.name
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]

  ok_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}

# ------------------------------------------------------------------------------
# Alarm notification confirmation DLQ
# Notify directly if delayed alarm confirmation cannot recover.
# ------------------------------------------------------------------------------

resource "aws_cloudwatch_metric_alarm" "cloudwatch_alarm_debounce_dlq" {
  alarm_name = "cloudwatch_alarm_debounce_dlq_has_messages"

  alarm_description = (
    "Triggered when CloudWatch alarm confirmations reach the DLQ"
  )

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"
  actions_enabled     = true

  metric_name = "ApproximateNumberOfMessagesVisible"
  namespace   = "AWS/SQS"
  period      = 60
  statistic   = "Maximum"

  dimensions = {
    QueueName = aws_sqs_queue.cloudwatch_alarm_debounce_dlq.name
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}

# ------------------------------------------------------------------------------
# Downstream specials remediation guard
# ------------------------------------------------------------------------------

resource "aws_cloudwatch_metric_alarm" "specials_guard_detected" {
  for_each = local.specials_remediation_active_consumers

  alarm_name = "downstream_specials_detected_${each.key}"

  alarm_description = "Triggered when downstream specials are detected for ${each.value.consumer}"

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "SpecialsDetected"
  namespace   = "EM/SpecialsGuard"
  period      = 300
  statistic   = "Sum"

  dimensions = {
    Consumer    = each.value.consumer
    Environment = local.environment_shorthand
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}

resource "aws_cloudwatch_metric_alarm" "specials_guard_cleanup_failed" {
  for_each = local.specials_remediation_active_consumers

  alarm_name = "downstream_specials_cleanup_failed_${each.key}"

  alarm_description = "Triggered when downstream specials cleanup fails for ${each.value.consumer}"

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "CleanupFailed"
  namespace   = "EM/SpecialsGuard"
  period      = 300
  statistic   = "Maximum"

  dimensions = {
    Consumer    = each.value.consumer
    Environment = local.environment_shorthand
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}

resource "aws_cloudwatch_metric_alarm" "specials_guard_heartbeat_missing" {
  for_each = local.specials_remediation_active_consumers

  alarm_name = "downstream_specials_guard_heartbeat_missing_${each.key}"

  alarm_description = "Triggered when the specials guard heartbeat is missing for ${each.value.consumer}"

  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  threshold           = 1
  treat_missing_data  = "breaching"

  actions_enabled = false

  metric_name = "GuardHeartbeat"
  namespace   = "EM/SpecialsGuard"
  period      = 900
  statistic   = "Sum"

  dimensions = {
    Consumer    = each.value.consumer
    Environment = local.environment_shorthand
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}

resource "aws_cloudwatch_metric_alarm" "specials_guard_lambda_errors" {
  count = local.specials_remediation_enabled ? 1 : 0

  alarm_name        = "downstream_specials_guard_lambda_errors"
  alarm_description = "Triggered when the specials remediation Lambda records errors"

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  actions_enabled = false

  metric_name = "Errors"
  namespace   = "AWS/Lambda"
  period      = 300
  statistic   = "Sum"

  dimensions = {
    FunctionName = module.live_feed_specials_remediator.lambda_function_name
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}

# ------------------------------------------------------------------------------
# Downstream reconciliation Lake Formation permission repair
# Alert only when automatic permission repair fails.
# ------------------------------------------------------------------------------

resource "aws_cloudwatch_metric_alarm" "downstream_reconciliation_lf_permission_repair_failed" {
  count = (
    local.is-preproduction || local.is-production ? 1 : 0
  )

  alarm_name = "downstream_reconciliation_lf_permission_repair_failed"

  alarm_description = (
    "Triggered when automatic Lake Formation permission repair fails"
  )

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  # Use EventBridge -> cloudwatch_alarm_threader -> incident automation.
  # Disable direct alarm actions to avoid duplicate Slack messages.
  actions_enabled = false

  metric_name = "PermissionRepairFailed"
  namespace   = "EM/LakeFormationPermissions"
  period      = 300
  statistic   = "Sum"

  dimensions = {
    Environment = local.environment_shorthand
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}

# ------------------------------------------------------------------------------
# Downstream reconciliation workflow failures
# Surface planner, replay, verification and dependency failures in Slack.
# ------------------------------------------------------------------------------

locals {
  downstream_reconciliation_state_machines = tomap({
    staged = {
      consumer = "STAGED"
      arn      = module.merge_into_mdss_staged_position.arn
    }
    ac = {
      consumer = "AC"
      arn      = module.merge_into_mdss_ac_position.arn
    }
    emdi = {
      consumer = "EMDI"
      arn      = module.merge_into_emdi_position.arn
    }
  })
}

resource "aws_cloudwatch_metric_alarm" "downstream_reconciliation_execution_failed" {
  for_each = (
    local.is-preproduction || local.is-production
    ? local.downstream_reconciliation_state_machines
    : tomap({})
  )

  alarm_name = "downstream_reconciliation_${each.key}_execution_failed"

  alarm_description = (
    "Triggered when ${each.value.consumer} downstream reconciliation fails"
  )

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  actions_enabled = true

  metric_name = "ExecutionsFailed"
  namespace   = "AWS/States"
  period      = 300
  statistic   = "Sum"

  dimensions = {
    StateMachineArn = each.value.arn
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}
# ------------------------------------------------------------------------------
# Downstream reconciliation assurance health
# Provide dashboard-only clean, unhealthy and unknown assurance indicators.
# ------------------------------------------------------------------------------

locals {
  downstream_reconciliation_assurance_consumers = toset([
    "STAGED",
    "AC",
    "EMDI",
  ])
}

resource "aws_cloudwatch_metric_alarm" "downstream_reconciliation_assurance_not_clean" {
  for_each = local.downstream_reconciliation_assurance_consumers

  alarm_name = (
    "downstream_reconciliation_${lower(each.value)}_assurance_not_clean"
  )

  alarm_description = (
    "${each.value} latest reconciliation assurance is not clean"
  )

  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 1
  threshold           = 1
  treat_missing_data  = "missing"

  actions_enabled = false

  metric_name = "ReconciliationAssuranceClean"
  namespace   = "EM/DownstreamReconciliation"
  period      = 300
  statistic   = "Minimum"

  dimensions = {
    Environment = local.environment_shorthand
    Consumer    = each.value
    Mode        = "status"
  }
}

# ------------------------------------------------------------------------------
# Downstream historical assurance
# Alert when an audit finds gaps, becomes stale, or the audit workflow fails.
# ------------------------------------------------------------------------------

locals {
  downstream_reconciliation_audit_consumers = toset([
    "AC",
    "EMDI",
  ])
}

resource "aws_cloudwatch_metric_alarm" "downstream_reconciliation_audit_gaps" {
  for_each = (
    local.is-preproduction || local.is-production
    ? local.downstream_reconciliation_audit_consumers
    : toset([])
  )

  alarm_name = (
    "downstream_reconciliation_${lower(each.value)}_historical_audit_gaps"
  )

  alarm_description = (
    "Triggered when ${each.value} historical assurance finds missing positions"
  )

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  actions_enabled = true

  metric_name = "HistoricalAuditMissingPositions"
  namespace   = "EM/DownstreamReconciliation"
  period      = 300
  statistic   = "Maximum"

  dimensions = {
    Environment = local.environment_shorthand
    Consumer    = each.value
    Mode        = "status"
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}

resource "aws_cloudwatch_metric_alarm" "downstream_reconciliation_audit_stale" {
  for_each = (
    local.is-preproduction || local.is-production
    ? local.downstream_reconciliation_audit_consumers
    : toset([])
  )

  alarm_name = (
    "downstream_reconciliation_${lower(each.value)}_historical_audit_stale"
  )

  alarm_description = (
    "Triggered when ${each.value} historical assurance is over 48 hours old"
  )

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 48
  treat_missing_data  = "notBreaching"

  actions_enabled = true

  metric_name = "HistoricalAuditAgeHours"
  namespace   = "EM/DownstreamReconciliation"
  period      = 300
  statistic   = "Maximum"

  dimensions = {
    Environment = local.environment_shorthand
    Consumer    = each.value
    Mode        = "status"
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}

resource "aws_cloudwatch_metric_alarm" "downstream_reconciliation_audit_execution_failed" {
  count = (
    local.is-preproduction || local.is-production ? 1 : 0
  )

  alarm_name = "downstream_reconciliation_historical_audit_execution_failed"

  alarm_description = (
    "Triggered when the downstream historical assurance workflow fails"
  )

  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  threshold           = 0
  treat_missing_data  = "notBreaching"

  actions_enabled = true

  metric_name = "ExecutionsFailed"
  namespace   = "AWS/States"
  period      = 300
  statistic   = "Sum"

  dimensions = {
    StateMachineArn = module.downstream_reconciliation_audit.arn
  }

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}


resource "aws_cloudwatch_log_metric_filter" "cadt_task_failed" {
  name           = "cadt-task-failed"
  log_group_name = aws_cloudwatch_log_group.ecs_cadt.name
  pattern        = "Dataset Check Failed"

  metric_transformation {
    name      = "CadtTaskFailureCount"
    namespace = "EMDS/ECS"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "cadt_task_failed" {
  alarm_name          = "cadt-ecs-task-failed"
  alarm_description   = "ECS task for create-a-derived-table (CADT) has failed. Check logs at https://eu-west-2.console.aws.amazon.com/cloudwatch/home?region=eu-west-2#logsV2:log-groups/log-group/$252Fecs$252Fcreate-a-derived-table"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "CadtTaskFailureCount"
  namespace           = "EMDS/ECS"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}

resource "aws_cloudwatch_log_metric_filter" "iceberg_split_error" {
  name           = "iceberg-split-error"
  log_group_name = aws_cloudwatch_log_group.ecs_cadt.name
  pattern        = "ICEBERG_CANNOT_OPEN_SPLIT"

  metric_transformation {
    name      = "IcebergSplitTableError"
    namespace = "EMDS/ECS"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "iceberg_split_error" {
  alarm_name          = "iceberg-split-error"
  alarm_description   = "Iceberg Split Error: https://eu-west-2.console.aws.amazon.com/cloudwatch/home?region=eu-west-2#logsV2:log-groups/log-group/$252Fecs$252Fcreate-a-derived-table"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "IcebergSplitTableError"
  namespace           = "EMDS/ECS"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}

resource "aws_cloudwatch_log_metric_filter" "iceberg_filesystem_error" {
  name           = "iceberg-filesystem-error"
  log_group_name = aws_cloudwatch_log_group.ecs_cadt.name
  pattern        = "ICEBERG_FILESYSTEM_ERROR"

  metric_transformation {
    name      = "IcebergFilesystemError"
    namespace = "EMDS/ECS"
    value     = "1"
  }
}

resource "aws_cloudwatch_metric_alarm" "iceberg_filesystem_error" {
  alarm_name          = "iceberg-filesystem-error"
  alarm_description   = "Iceberg Filesystem Error Error: https://eu-west-2.console.aws.amazon.com/cloudwatch/home?region=eu-west-2#logsV2:log-groups/log-group/$252Fecs$252Fcreate-a-derived-table"
  comparison_operator = "GreaterThanOrEqualToThreshold"
  evaluation_periods  = 1
  metric_name         = "IcebergFilesystemError"
  namespace           = "EMDS/ECS"
  period              = 300
  statistic           = "Sum"
  threshold           = 1
  treat_missing_data  = "notBreaching"

  alarm_actions = [
    aws_sns_topic.emds_alerts.arn,
  ]
}
