# PDC token rotation contract
locals {
  pdc_rotation_interval_days = 30
  pdc_token_grace_days       = 7

  # The reconciler, not Terraform, owns these native rotation schedules once the agents connect.
  gc_pdc_enrolment_accounts = {
    for name, id in local.gc_pdc_accounts : name => id
    if try(local.environment_configuration_gc.pdc_token_rotator.bootstrap_enabled, false)
  }

  pdc_token_lifetime_days = local.pdc_rotation_interval_days + local.pdc_token_grace_days

  gc_pdc_rotator_role_name = "grafana-pdc-token-rotator"

  gc_pdc_rotation_tags = {
    for account_name, account_id in local.gc_pdc_accounts : account_name => merge(
      {
        "pdc:bootstrap"              = "true"
        "pdc:rotation-interval-days" = tostring(local.pdc_rotation_interval_days)
        "pdc:tenant-account-id"      = account_id
        "pdc:access-policy-id"       = grafana_cloud_private_data_source_connect_network.account[account_name].pdc_network_id
        "pdc:region"                 = grafana_cloud_private_data_source_connect_network.account[account_name].region
        "pdc:stack-id"               = grafana_cloud_stack.observability_platform.id
        "pdc:token-ttl-seconds"      = tostring(local.pdc_token_lifetime_days * 24 * 60 * 60)
        "pdc:ecs-region"             = data.aws_region.current.name
        "pdc:ecs-cluster"            = "grafana-pdc-agent"
        "pdc:ecs-service"            = "grafana-pdc-agent"
      },
      length(local.gc_pdc_rotator_deployments) > 0 ? {
        "pdc:rotator-stack-id" = grafana_cloud_stack.observability_platform.id
      } : {}
    )
  }
}

# First token issuance for new PDC accounts
# local-exec uses the apply runner's credentials, not the Terraform AWS provider session.
resource "aws_lambda_permission" "gc_pdc_bootstrap" {
  for_each = {
    for key, config in local.gc_pdc_rotator_deployments : key => config
    if config.bootstrap_enabled && length(local.gc_pdc_accounts) > 0
  }

  statement_id  = "AllowPdcBootstrapFromApply"
  action        = "lambda:InvokeFunction"
  function_name = module.grafana_pdc_token_rotator[each.key].lambda_function_arn
  principal     = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/github-actions-apply"
}

resource "terraform_data" "gc_pdc_bootstrap" {
  for_each = local.gc_pdc_accounts

  # No replacement triggers: image upgrades, schedule enrolment and removal must never issue tokens.
  lifecycle {
    precondition {
      condition     = try(local.environment_configuration_gc.pdc_token_rotator.bootstrap_enabled, false)
      error_message = "A new PDC opt-in requires a reviewed bootstrap-capable rotator release before deploying its agents."
    }
  }

  provisioner "local-exec" {
    command = "python3 \"${path.module}/contrib/bootstrap-pdc-secret.py\""
    environment = {
      PDC_FUNCTION_ARN = module.grafana_pdc_token_rotator["this"].lambda_function_arn
      PDC_SECRET_ARN   = aws_secretsmanager_secret.gc_pdc_token[each.key].arn
    }
  }

  depends_on = [
    aws_secretsmanager_secret_policy.gc_pdc_token,
    aws_lambda_permission.gc_pdc_bootstrap,
    module.grafana_pdc_token_rotator,
  ]
}

# Enrolment of bootstrapped accounts into native rotation schedules
locals {
  gc_pdc_enrolment_delivery_alarm_names = {
    for name in keys(local.gc_pdc_enrolment_accounts) : name => "pdc-enrol-${name}-delivery-failed"
  }
}

resource "aws_cloudwatch_event_rule" "gc_pdc_enrolment" {
  for_each = local.gc_pdc_enrolment_accounts

  name                = "pdc-enrol-${each.key}"
  description         = "Check PDC rotation readiness for ${each.key}"
  schedule_expression = "rate(1 hour)"

  depends_on = [terraform_data.gc_pdc_bootstrap]
}

resource "aws_lambda_permission" "gc_pdc_enrolment_tick" {
  for_each = length(local.gc_pdc_enrolment_accounts) > 0 ? local.gc_pdc_rotator_deployments : {}

  action         = "lambda:InvokeFunction"
  function_name  = module.grafana_pdc_token_rotator["this"].lambda_function_arn
  principal      = "events.amazonaws.com"
  source_arn     = "arn:aws:events:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:rule/pdc-enrol-*"
  source_account = data.aws_caller_identity.current.account_id

  depends_on = [aws_cloudwatch_event_rule.gc_pdc_enrolment]
}

resource "aws_lambda_permission" "gc_pdc_enrolment_rotation" {
  for_each = length(local.gc_pdc_enrolment_accounts) > 0 ? local.gc_pdc_rotator_deployments : {}

  action         = "lambda:InvokeFunction"
  function_name  = module.grafana_pdc_token_rotator["this"].lambda_function_arn
  principal      = "secretsmanager.amazonaws.com"
  source_arn     = local.gc_pdc_secret_arn_pattern
  source_account = data.aws_caller_identity.current.account_id

  depends_on = [terraform_data.gc_pdc_bootstrap]
}

resource "aws_cloudwatch_event_target" "gc_pdc_enrolment" {
  for_each = aws_cloudwatch_event_rule.gc_pdc_enrolment

  rule      = each.value.name
  target_id = "enrol-rotation"
  arn       = module.grafana_pdc_token_rotator["this"].lambda_function_arn
  input = jsonencode({
    Step     = "enrolRotation"
    SecretId = aws_secretsmanager_secret.gc_pdc_token[each.key].arn
  })

  depends_on = [aws_lambda_permission.gc_pdc_enrolment_tick, aws_lambda_permission.gc_pdc_enrolment_rotation]
}

# Delivery failures never reach Lambda, so the rotator's Errors alarm cannot see them.
resource "aws_cloudwatch_metric_alarm" "gc_pdc_enrolment_delivery" {
  for_each = aws_cloudwatch_event_rule.gc_pdc_enrolment

  alarm_name          = local.gc_pdc_enrolment_delivery_alarm_names[each.key]
  alarm_description   = "EventBridge failed to deliver the PDC enrolment tick for ${each.key}"
  namespace           = "AWS/Events"
  metric_name         = "FailedInvocations"
  dimensions          = { RuleName = each.value.name }
  statistic           = "Sum"
  period              = 60
  evaluation_periods  = 1
  threshold           = 0
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.gc_pdc_failure_alerts["this"].arn]
}
