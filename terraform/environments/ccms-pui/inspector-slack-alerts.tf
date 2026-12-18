resource "aws_cloudwatch_event_rule" "inspector_findings" {
  count = local.is-development ? 1 : 0

  name  = "${local.application_name}-inspector-findings"
  state = "ENABLED"
  event_pattern = jsonencode({
    source      = ["aws.inspector2"]
    detail-type = ["Inspector2 Finding"]
    detail = {
      severity = ["CRITICAL"]
      status   = ["ACTIVE"]
    }
  })
}

resource "aws_cloudwatch_event_target" "inspector_findings_to_sns" {
  count = local.is-development ? 1 : 0

  rule      = aws_cloudwatch_event_rule.inspector_findings[0].name
  target_id = "inspector-findings-to-sns"
  arn       = aws_sns_topic.cloudwatch_alerts.arn
}
