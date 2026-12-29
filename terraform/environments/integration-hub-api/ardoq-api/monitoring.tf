resource "aws_cloudwatch_metric_alarm" "ardoq_report_errors" {
  count = local.create_service ? 1 : 0

  alarm_name          = "${local.application_name}-${local.component_name}-report-errors"
  alarm_description   = "Ardoq report Lambda errors in a five-minute window"
  namespace           = "AWS/Lambda"
  metric_name         = "Errors"
  statistic           = "Sum"
  period              = 300
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  dimensions = {
    FunctionName = module.lambda_ardoq_report[0].lambda_function_name
  }
  tags = local.tags
}
