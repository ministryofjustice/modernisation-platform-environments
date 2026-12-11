data "aws_sns_topic" "pagerduty" {
  for_each = toset(["high-priority", "low-priority"])

  name = "pagerduty-${each.key}"
}

module "cloudwatch_metric_alarms" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  for_each = local.cloudwatch_metric_alarms

  source  = "terraform-aws-modules/cloudwatch/aws//modules/metric-alarm"
  version = "6.0.0"

  alarm_name          = "${local.pattern_name}-${each.key}"
  alarm_description   = each.value.alarm_description
  comparison_operator = each.value.comparison_operator
  dimensions          = each.value.dimensions
  evaluation_periods  = each.value.evaluation_periods
  metric_name         = each.value.metric_name
  namespace           = each.value.namespace
  period              = each.value.period
  statistic           = each.value.statistic
  threshold           = each.value.threshold
  treat_missing_data  = "notBreaching"
  alarm_actions       = local.cloudwatch_alarm_actions[each.key]
  ok_actions          = local.cloudwatch_alarm_actions[each.key]

  tags = local.tags
}

resource "aws_cloudwatch_log_metric_filter" "manual_intervention_required" {
  name           = "${local.pattern_name}-required"
  log_group_name = module.lambda_emitter.lambda_cloudwatch_log_group_name
  pattern        = "{ $.outcome = \"emitted\" }"
  metric_transformation {
    name      = "ManualInterventionRequired"
    namespace = "IntegrationHub/ManualIntervention"
    value     = "1"
    dimensions = {
      ReasonCode = "$.reasonCode"
    }
  }
}

resource "aws_cloudwatch_log_metric_filter" "emitter_record_failures" {
  name           = "${local.pattern_name}-emitter-record-failures"
  log_group_name = module.lambda_emitter.lambda_cloudwatch_log_group_name
  pattern        = "{ $.outcome = \"failed\" }"
  metric_transformation {
    name      = "EmitterRecordFailures"
    namespace = "IntegrationHub/ManualIntervention"
    value     = "1"
  }
}

resource "aws_cloudwatch_log_metric_filter" "notifier_record_failures" {
  name           = "${local.pattern_name}-notifier-record-failures"
  log_group_name = module.lambda_notifier.lambda_cloudwatch_log_group_name
  pattern        = "{ $.outcome = \"failed\" }"
  metric_transformation {
    name      = "NotifierRecordFailures"
    namespace = "IntegrationHub/ManualIntervention"
    value     = "1"
  }
}
