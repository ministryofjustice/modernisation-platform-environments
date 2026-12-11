locals {
  monitored_dlqs = {
    ingest-eventbridge = module.sqs_ingest_eventbridge_dlq.queue_name
    ingest-sns         = module.sqs_ingest_sns_dlq.queue_name
    ingest-processing  = module.sqs_ingest_dlq.queue_name
    notify-eventbridge = module.sqs_notify_eventbridge_dlq.queue_name
    notify-sns         = module.sqs_notify_sns_dlq.queue_name
    notify-processing  = module.sqs_notify_dlq.queue_name
  }

  cloudwatch_metric_alarms = merge(
    {
      for stage, queue in local.monitored_dlqs : "${stage}-dlq" => {
        alarm_description   = "Unresolved ${stage} manual intervention dead letters need investigation"
        comparison_operator = "GreaterThanThreshold"
        dimensions          = { QueueName = queue }
        evaluation_periods  = 1
        metric_name         = "ApproximateNumberOfMessagesVisible"
        namespace           = "AWS/SQS"
        period              = 300
        statistic           = "Maximum"
        threshold           = 0
      }
    },
    {
      "emitter-errors" = {
        alarm_description   = "Manual intervention emitter invocation failed"
        comparison_operator = "GreaterThanThreshold"
        dimensions          = { FunctionName = module.lambda_emitter.lambda_function_name }
        evaluation_periods  = 1
        metric_name         = "Errors"
        namespace           = "AWS/Lambda"
        period              = 300
        statistic           = "Sum"
        threshold           = 0
      }
      "emitter-record-failures" = {
        alarm_description   = "Manual intervention emitter returned failed SQS records"
        comparison_operator = "GreaterThanThreshold"
        dimensions          = {}
        evaluation_periods  = 1
        metric_name         = "EmitterRecordFailures"
        namespace           = "IntegrationHub/ManualIntervention"
        period              = 300
        statistic           = "Sum"
        threshold           = 0
      }
      "emitter-throttles" = {
        alarm_description   = "Manual intervention emitter has been throttled"
        comparison_operator = "GreaterThanThreshold"
        dimensions          = { FunctionName = module.lambda_emitter.lambda_function_name }
        evaluation_periods  = 1
        metric_name         = "Throttles"
        namespace           = "AWS/Lambda"
        period              = 300
        statistic           = "Sum"
        threshold           = 0
      }
      "emitter-duration" = {
        alarm_description   = "Manual intervention emitter is approaching its 60-second timeout"
        comparison_operator = "GreaterThanThreshold"
        dimensions          = { FunctionName = module.lambda_emitter.lambda_function_name }
        evaluation_periods  = 1
        metric_name         = "Duration"
        namespace           = "AWS/Lambda"
        period              = 300
        statistic           = "Average"
        threshold           = 50000
      }
      "notifier-errors" = {
        alarm_description   = "Manual intervention notifier invocation failed"
        comparison_operator = "GreaterThanThreshold"
        dimensions          = { FunctionName = module.lambda_notifier.lambda_function_name }
        evaluation_periods  = 1
        metric_name         = "Errors"
        namespace           = "AWS/Lambda"
        period              = 300
        statistic           = "Sum"
        threshold           = 0
      }
      "notifier-record-failures" = {
        alarm_description   = "Manual intervention notifier returned failed SQS records"
        comparison_operator = "GreaterThanThreshold"
        dimensions          = {}
        evaluation_periods  = 1
        metric_name         = "NotifierRecordFailures"
        namespace           = "IntegrationHub/ManualIntervention"
        period              = 300
        statistic           = "Sum"
        threshold           = 0
      }
      "notifier-throttles" = {
        alarm_description   = "Manual intervention notifier has been throttled"
        comparison_operator = "GreaterThanThreshold"
        dimensions          = { FunctionName = module.lambda_notifier.lambda_function_name }
        evaluation_periods  = 1
        metric_name         = "Throttles"
        namespace           = "AWS/Lambda"
        period              = 300
        statistic           = "Sum"
        threshold           = 0
      }
      "notifier-duration" = {
        alarm_description   = "Manual intervention notifier is approaching its 60-second timeout"
        comparison_operator = "GreaterThanThreshold"
        dimensions          = { FunctionName = module.lambda_notifier.lambda_function_name }
        evaluation_periods  = 1
        metric_name         = "Duration"
        namespace           = "AWS/Lambda"
        period              = 300
        statistic           = "Average"
        threshold           = 50000
      }
      "ingest-oldest-message-age" = {
        alarm_description   = "Manual intervention ingest messages have waited more than 15 minutes"
        comparison_operator = "GreaterThanThreshold"
        dimensions          = { QueueName = module.sqs_ingest.queue_name }
        evaluation_periods  = 1
        metric_name         = "ApproximateAgeOfOldestMessage"
        namespace           = "AWS/SQS"
        period              = 300
        statistic           = "Maximum"
        threshold           = 900
      }
      "notify-oldest-message-age" = {
        alarm_description   = "Manual intervention notification messages have waited more than 15 minutes"
        comparison_operator = "GreaterThanThreshold"
        dimensions          = { QueueName = module.sqs_notify.queue_name }
        evaluation_periods  = 1
        metric_name         = "ApproximateAgeOfOldestMessage"
        namespace           = "AWS/SQS"
        period              = 300
        statistic           = "Maximum"
        threshold           = 900
      }
    }
  )

  high_priority_alarm_actions = local.is-production ? [data.aws_sns_topic.pagerduty["high-priority"].arn] : [data.aws_sns_topic.pagerduty["low-priority"].arn]
  low_priority_alarm_actions  = local.is-production ? [data.aws_sns_topic.pagerduty["low-priority"].arn] : []
  cloudwatch_alarm_actions = {
    for name in keys(local.cloudwatch_metric_alarms) :
    name => contains([for stage in keys(local.monitored_dlqs) : "${stage}-dlq"], name) ? local.high_priority_alarm_actions : local.low_priority_alarm_actions
  }
}
