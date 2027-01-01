locals {
  securityhub_event_bus_name = "securityhub-central"

  ccms_account_ids = [
    for account_name, _ in lookup(
      lookup(local.environment_configuration_amg.tenant_configuration, "ccms", {}),
      "aws_accounts",
      {}
    ) :
    local.all_account_ids[account_name]
    if contains(keys(local.all_account_ids), account_name)
  ]

  securityhub_source_account_ids = sort(distinct(concat(
    [
      for account_name, account_id in local.environment_management.account_ids : account_id
      if can(regex("^core-", account_name))
    ],
    local.ccms_account_ids
  )))

  securityhub_account_name_map = {
    for account_name, account_id in local.all_account_ids :
    account_id => account_name if contains(local.securityhub_source_account_ids, account_id)
  }
}

# Central event bus (eu-west-2)
resource "aws_cloudwatch_event_bus" "securityhub_central" {
  name = local.securityhub_event_bus_name
}

data "aws_iam_policy_document" "securityhub_central_bus_policy" {
  statement {
    sid    = "AllowCoreAccountsPutEvents"
    effect = "Allow"
    actions = [
      "events:PutEvents"
    ]

    principals {
      type        = "AWS"
      identifiers = [for id in local.securityhub_source_account_ids : "arn:aws:iam::${id}:root"]
    }

    resources = [aws_cloudwatch_event_bus.securityhub_central.arn]
  }
}

resource "aws_cloudwatch_event_bus_policy" "securityhub_central" {
  event_bus_name = aws_cloudwatch_event_bus.securityhub_central.name
  policy         = data.aws_iam_policy_document.securityhub_central_bus_policy.json
}

resource "aws_cloudwatch_event_rule" "securityhub_new_high_critical" {
  name           = "securityhub-new-high-critical-to-logs"
  event_bus_name = aws_cloudwatch_event_bus.securityhub_central.name
  description    = "Routes NEW HIGH/CRITICAL Security Hub findings from core accounts into the metric ingester Lambda."

  event_pattern = jsonencode({
    "source" : ["aws.securityhub"],
    "detail-type" : ["Security Hub Findings - Imported"],
    "detail" : {
      "findings" : {
        "Severity" : { "Label" : ["HIGH", "CRITICAL"] },
        "Workflow" : { "Status" : ["NEW"] }
      }
    }
  })
}

resource "aws_cloudwatch_event_target" "securityhub_to_metrics" {
  rule           = aws_cloudwatch_event_rule.securityhub_new_high_critical.name
  event_bus_name = aws_cloudwatch_event_bus.securityhub_central.name
  target_id      = "SecurityHubMetricIngester"
  arn            = module.securityhub_metric_ingester.lambda_function_arn
}

# Lambda that turns Security Hub findings into CloudWatch metrics
module "securityhub_metric_ingester" {
  source  = "terraform-aws-modules/lambda/aws"
  version = "8.13.4"

  function_name = "securityhub-metric-ingester"
  description   = "Publishes enriched Security Hub metrics for Grafana"
  handler       = "app.handler"
  runtime       = "python3.12"
  memory_size   = 512
  timeout       = 120
  tags          = local.tags

  source_path = "${path.module}/lambda/securityhub_metrics"

  publish                           = true
  cloudwatch_logs_retention_in_days = 90

  environment_variables = {
    METRIC_NAMESPACE   = "ObservabilityPlatform/SecurityHub"
    METRIC_NAME        = "SecurityHubFindings"
    ACCOUNT_NAMES_JSON = jsonencode(local.securityhub_account_name_map)
  }

  attach_policy_statements = true
  policy_statements = {
    cloudwatch = {
      sid       = "AllowPutMetricData"
      effect    = "Allow"
      actions   = ["cloudwatch:PutMetricData"]
      resources = ["*"]
    }
  }

  allowed_triggers = {
    securityhub_events = {
      principal  = "events.amazonaws.com"
      source_arn = aws_cloudwatch_event_rule.securityhub_new_high_critical.arn
    }
  }
}
