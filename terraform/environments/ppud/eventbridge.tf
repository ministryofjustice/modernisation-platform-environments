#####################################################################
# Eventbridge Buses, Rules and Schedules (to invoke Lambda functions)
#####################################################################

################################
# Eventbridge Buses and Policies
################################

resource "aws_cloudwatch_event_bus" "ppud_security" {
  name = "ppud_security"
}

resource "aws_cloudwatch_event_bus_policy" "ppud_security" {
  event_bus_name = aws_cloudwatch_event_bus.ppud_security.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowAWSServicesPutEvents"
      Effect    = "Allow"
      Principal = { Service = ["acm.amazonaws.com"] }
      Action    = "events:PutEvents"
      Resource  = aws_cloudwatch_event_bus.ppud_security.arn
    }]
  })
}

resource "aws_cloudwatch_event_bus" "ppud_operations" {
  name = "ppud_operations"
}

resource "aws_cloudwatch_event_bus_policy" "ppud_operations" {
  event_bus_name = aws_cloudwatch_event_bus.ppud_operations.name
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowAWSServicesPutEvents"
      Effect    = "Allow"
      Principal = { Service = ["ssm.amazonaws.com", "s3.amazonaws.com"] }
      Action    = "events:PutEvents"
      Resource  = aws_cloudwatch_event_bus.ppud_operations.arn
    }]
  })
}

###################
# Eventbridge Rules
###################

###########################################################
# EventBridge Rule for Malware Scan Completion Events
###########################################################


locals {
  send_malware_scan_notification_envs = {
    for k, v in local.lambda_instances_map :
    k => v
    if startswith(k, "send_malware_scan_notification")
  }
}

resource "aws_cloudwatch_event_rule" "ppud_malware_scan_completed" {
  for_each       = local.send_malware_scan_notification_envs
  name           = "ppud-malware-scan-completed-${each.value.env}"
  description    = "Capture malware scan completed events from EC2 instances"
  event_bus_name = aws_cloudwatch_event_bus.ppud_security.name
  event_pattern  = <<EOF
{
  "source": ["ppud.malware"],
  "detail-type": ["Malware Scan Completed"]
}
EOF
  tags = {
    Function    = each.value.func_name
    Environment = each.value.env
  }
}

resource "aws_cloudwatch_event_target" "trigger_lambda_malware_scan_completed" {
  for_each       = local.send_malware_scan_notification_envs
  rule           = aws_cloudwatch_event_rule.ppud_malware_scan_completed[each.key].name
  event_bus_name = aws_cloudwatch_event_bus.ppud_security.name
  target_id      = "send_malware_scan_notification_${each.value.env}"
  arn            = aws_lambda_function.lambda_functions[each.key].arn
}

resource "aws_lambda_permission" "allow_eventbridge_malware_scan_completed" {
  for_each      = local.send_malware_scan_notification_envs
  statement_id  = "AllowExecutionFromEventBridge-${each.value.env}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.lambda_functions[each.key].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.ppud_malware_scan_completed[each.key].arn
}

#####################################################
# Eventbridge Rule to check for Expiring Certificates
#####################################################

# Lambda instances for check_certificate_expiration
locals {
  certificate_expiration_envs = {
    for k, v in local.lambda_instances_map :
    k => v
    if startswith(k, "check_certificate_expiration")
  }
}

# EventBridge Rules for Certificate Expiration
resource "aws_cloudwatch_event_rule" "certificate_approaching_expiration" {
  for_each       = local.certificate_expiration_envs
  name           = "Certificate-Approaching-Expiration-${each.value.env}"
  description    = "PPUD certificate is approaching expiration"
  event_bus_name = aws_cloudwatch_event_bus.ppud_security.name
  event_pattern  = <<EOF
{
  "source": [ "aws.acm"],
  "detail-type": ["ACM Certificate Approaching Expiration"]
}
EOF
  tags = {
    Function    = each.value.func_name
    Environment = each.value.env
  }
}

resource "aws_cloudwatch_event_target" "trigger_lambda_certificate_approaching_expiration" {
  for_each       = local.certificate_expiration_envs
  rule           = aws_cloudwatch_event_rule.certificate_approaching_expiration[each.key].name
  event_bus_name = aws_cloudwatch_event_bus.ppud_security.name
  target_id      = "certificate_approaching_expiration_${each.value.env}"
  arn            = aws_lambda_function.lambda_functions[each.key].arn
}

resource "aws_lambda_permission" "allow_cloudwatch_certificate_approaching_expiration" {
  for_each      = local.certificate_expiration_envs
  statement_id  = "AllowExecutionFromEventBridge-${each.value.env}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.lambda_functions[each.key].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.certificate_approaching_expiration[each.key].arn
}

######################################################
# Eventbridge Rule to check for SSM Parameter Updates
######################################################

# Lambda instances for ssm parameter syncing to waf
locals {
  sync_ssm_to_waf_envs = {
    for k, v in local.lambda_instances_map :
    k => v
    if startswith(k, "sync_ssm_to_waf")
  }
}

resource "aws_cloudwatch_event_rule" "sync_ssm_to_waf" {
  for_each       = local.sync_ssm_to_waf_envs
  name           = "SSM-Parameter-Sync-to-IP-Set-${each.value.env}"
  description    = "Triggers Lambda when SSM parameters change"
  event_bus_name = aws_cloudwatch_event_bus.ppud_operations.name
  event_pattern  = <<EOF
{
  "source": ["aws.ssm"],
  "detail-type": ["Parameter Store Change"],
  "detail": {
    "name": ["/waf/ip_block_list", "/waf/circle_ci_waf_ip_set", "/waf/ncsc_waf_ip_set", "/waf/wam_user_waf_ip_set"]
  }
}
EOF
  tags = {
    Function    = each.value.func_name
    Environment = each.value.env
  }
}

resource "aws_cloudwatch_event_target" "trigger_lambda_sync_ssm_to_waf" {
  for_each       = local.sync_ssm_to_waf_envs
  rule           = aws_cloudwatch_event_rule.sync_ssm_to_waf[each.key].name
  event_bus_name = aws_cloudwatch_event_bus.ppud_operations.name
  target_id      = "sync_to_ssm_waf_${each.value.env}"
  arn            = aws_lambda_function.lambda_functions[each.key].arn
}

resource "aws_lambda_permission" "allow_cloudwatch_sync_ssm_to_waf" {
  for_each      = local.sync_ssm_to_waf_envs
  statement_id  = "AllowExecutionFromEventBridge-${each.value.env}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.lambda_functions[each.key].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.sync_ssm_to_waf[each.key].arn
}

######################################################
# Eventbridge Rule for SSM Patch Completion
######################################################

locals {
  ssm_patch_notification_envs = {
    for k, v in local.lambda_instances_map :
    k => v
    if startswith(k, "ssm_patch_notification")
  }
}

resource "aws_cloudwatch_event_rule" "ssm_patch_completion" {
  for_each       = local.ssm_patch_notification_envs
  name           = "SSM-Patch-Completion-${each.value.env}"
  description    = "Triggers when SSM patch maintenance window completes"
  event_bus_name = aws_cloudwatch_event_bus.ppud_operations.name
  event_pattern  = <<EOF
{
  "source": ["aws.ssm"],
  "detail-type": ["Maintenance Window Execution State-change Notification"],
  "detail": {
    "status": ["SUCCESS", "FAILED", "TIMED_OUT"]
  }
}
EOF
  tags = {
    Function    = each.value.func_name
    Environment = each.value.env
  }
}

resource "aws_cloudwatch_event_target" "trigger_lambda_ssm_patch_completion" {
  for_each       = local.ssm_patch_notification_envs
  rule           = aws_cloudwatch_event_rule.ssm_patch_completion[each.key].name
  event_bus_name = aws_cloudwatch_event_bus.ppud_operations.name
  target_id      = "ssm_patch_completion_${each.value.env}"
  arn            = aws_lambda_function.lambda_functions[each.key].arn
}

resource "aws_lambda_permission" "allow_eventbridge_ssm_patch_completion" {
  for_each      = local.ssm_patch_notification_envs
  statement_id  = "AllowExecutionFromEventBridge-${each.value.env}"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.lambda_functions[each.key].function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.ssm_patch_completion[each.key].arn
}

######################################################
# EventBridge Rule for S3 Replication Failures
######################################################

resource "aws_cloudwatch_event_rule" "s3_replication_failure" {
  name           = "s3-replication-failure"
  description    = "Capture S3 replication failure events"
  event_bus_name = aws_cloudwatch_event_bus.ppud_operations.name
  event_pattern  = <<EOF
{
  "source": ["aws.s3"],
  "detail-type": ["AWS API Call via CloudTrail"],
  "detail": {
    "userIdentity": {
      "invokedBy": ["s3.amazonaws.com"]
    },
    "errorCode": [{ "exists": true }],
    "eventName": ["PutObject", "ReplicateObject", "ReplicateDelete", "ReplicateTags"]
}
}
EOF
}

resource "aws_cloudwatch_event_target" "s3_replication_failure" {
  rule           = aws_cloudwatch_event_rule.s3_replication_failure.name
  event_bus_name = aws_cloudwatch_event_bus.ppud_operations.name
  target_id      = "s3-replication-failure-logs"
  arn            = aws_cloudwatch_log_group.s3_replication_failure.arn
}

resource "aws_cloudwatch_event_target" "s3_replication_failure_sns" {
  rule           = aws_cloudwatch_event_rule.s3_replication_failure.name
  event_bus_name = aws_cloudwatch_event_bus.ppud_operations.name
  target_id      = "s3-replication-failure-sns"
  arn = (
    local.is-production ? aws_sns_topic.cw_alerts[0].arn :
    local.is-preproduction ? aws_sns_topic.cw_uat_alerts[0].arn :
    aws_sns_topic.cw_dev_alerts[0].arn
  )
}

resource "aws_sns_topic_policy" "s3_replication_failure" {
  arn = (
    local.is-production ? aws_sns_topic.cw_alerts[0].arn :
    local.is-preproduction ? aws_sns_topic.cw_uat_alerts[0].arn :
    aws_sns_topic.cw_dev_alerts[0].arn
  )
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "events.amazonaws.com" }
      Action    = "sns:Publish"
      Resource = (
        local.is-production ? aws_sns_topic.cw_alerts[0].arn :
        local.is-preproduction ? aws_sns_topic.cw_uat_alerts[0].arn :
        aws_sns_topic.cw_dev_alerts[0].arn
      )
    }]
  })
}

#################################
# EventBridge Scheduler Schedules 
#################################

locals {
  # EventBridge Scheduler configurations
  lambda_schedules = {
    securityhub_critical_report = {
      environments = ["development", "preproduction", "production"]
      schedule     = "cron(0 7 ? * MON-FRI *)"
      description  = "Trigger Lambda at 07:00 each Monday through Friday"
      timezone     = "Europe/London"
    }
    securityhub_monthly_report = {
      environments = ["development", "preproduction", "production"]
      schedule     = "cron(0 1 1 * ? *)"
      description  = "Trigger Lambda at 01:00 on the 1st day of every month"
      timezone     = "Europe/London"
    }
    disable_cpu_alarms = {
      environments = ["production"]
      schedule     = "cron(0 20 ? * FRI *)"
      description  = "Trigger Lambda at 20:00 every Friday"
      timezone     = "Europe/London"
    }
    enable_cpu_alarms = {
      environments = ["production"]
      schedule     = "cron(0 9 ? * MON *)"
      description  = "Trigger Lambda at 10:00 every Monday"
      timezone     = "Europe/London"
    }
    start_malware_scanner = {
      environments = ["production"]
      schedule     = "cron(0 20 ? * FRI *)"
      description  = "Trigger Lambda at 20:00 every Friday"
      timezone     = "Europe/London"
    }
    stop_malware_scanner = {
      environments = ["production"]
      schedule     = "cron(0 6 ? * MON *)"
      description  = "Trigger Lambda at 06:00 every Monday"
      timezone     = "Europe/London"
    }
    start_malware_scanner2 = {
      environments = ["production"]
      schedule     = "cron(30 19 ? * 3#3 *)"
      description  = "Trigger Lambda at 19:30 every 4th Tuesday of the month / Temporary amended from 3#4 to 3#3 for December patching."
      timezone     = "Europe/London"
    }
    stop_malware_scanner2 = {
      environments = ["production"]
      schedule     = "cron(0 8 ? * 4#3 *)"
      description  = "Trigger Lambda at 08:00 every 4th Wednesday of the month / Temporary amended to 4#3 for December patching - to be set at 4#4 afterwards"
      timezone     = "Europe/London"
    }
    disk_info_report = {
      environments = ["production"]
      schedule     = "cron(0 7 ? * MON *)"
      description  = "Trigger Lambda at 07:00 each Monday"
      timezone     = "Europe/London"
    }
    email_info_report = {
      environments = ["production"]
      schedule     = "cron(15 7 ? * MON *)"
      description  = "Trigger Lambda at 07:15 each Monday"
      timezone     = "Europe/London"
    }
    send_cpu_graph = {
      environments = ["production"]
      schedule     = "cron(5 17 ? * MON-FRI *)"
      description  = "Trigger Lambda at 17:05 on weekdays"
      timezone     = "Europe/London"
    }
    ppud_elb_get_trt_data = {
      environments = ["production"]
      schedule     = "cron(0 0 ? * * *)"
      description  = "Trigger Lambda at 00:00 every day"
      timezone     = "Europe/London"
    }
    ppud_elb_calculate_trt_data = {
      environments = ["production"]
      schedule     = "cron(0 2 1 * ? *)"
      description  = "Trigger Lambda at 02:00 on the 1st day of every month"
      timezone     = "Europe/London"
    }
    ppud_elb_get_uptime_data = {
      environments = ["production"]
      schedule     = "cron(0 0 ? * * *)"
      description  = "Trigger Lambda at 00:00 every day"
      timezone     = "Europe/London"
    }
    ppud_elb_calculate_uptime_data = {
      environments = ["production"]
      schedule     = "cron(0 2 1 * ? *)"
      description  = "Trigger Lambda at 02:00 on the 1st day of every month"
      timezone     = "Europe/London"
    }
    wam_web_traffic_analysis = {
      environments = ["production"]
      schedule     = "cron(0 1 15 * ? *)"
      description  = "Trigger Lambda at 01:00 every 15th of the month"
      timezone     = "Europe/London"
    }
    ppud_elb_daily_trt_graph = {
      environments = ["production"]
      schedule     = "cron(0 18 ? * MON-FRI *)"
      description  = "Trigger Lambda at 18:00 each Monday through Friday"
      timezone     = "Europe/London"
    }
    wam_elb_daily_trt_graph = {
      environments = ["production"]
      schedule     = "cron(0 18 ? * MON-FRI *)"
      description  = "Trigger Lambda at 18:00 each Monday through Friday"
      timezone     = "Europe/London"
    }
    wam_waf_analysis = {
      environments = ["development", "preproduction"]
      schedule     = "cron(15 7 ? * MON *)"
      description  = "Trigger Lambda at 07:15 each Monday"
      timezone     = "Europe/London"
    }
    wam_waf_analysis_monthly = {
      environments = ["development"]
      schedule     = "cron(0 2 1 * ? *)"
      description  = "Trigger Lambda at 07:00 on the 1st day of every month"
      timezone     = "Europe/London"
    }
    suppress_securityhub_findings = {
      environments = ["development", "preproduction", "production"]
      schedule     = "cron(15 7 ? * MON-FRI *)"
      description  = "Trigger Lambda at 07:15 on weekdays"
      timezone     = "Europe/London"
    }
    check_internal_certificate_expiration = {
      environments = ["development", "preproduction", "production"]
      schedule     = "cron(0 8 ? * MON-FRI *)"
      description  = "Trigger Lambda at 08:00 on weekdays"
      timezone     = "Europe/London"
    }
    /*
    check_elb_trt_alarm = {
      environments = ["production"]
      schedule     = "cron(0 * ? * * *)"
      description  = "Trigger Lambda every hour"
      timezone     = "Europe/London"
    }
    ppud_elb_daily_connections_graph = {
      environments = ["production"]
      schedule     = "cron(15 20 ? * MON-FRI *)"
      description  = "Trigger Lambda at 20:15 each Monday through Friday"
      timezone     = "Europe/London"
    }
    wam_elb_daily_connections_graph = {
      environments = ["production"]
      schedule     = "cron(15 20 ? * MON-FRI *)"
      description  = "Trigger Lambda at 20:15 each Monday through Friday"
      timezone     = "Europe/London"
    }
    */
  }

  # Generate schedule map for current environment
  current_schedules = {
    for name, config in local.lambda_schedules :
    name => config
    if contains(config.environments, local.environment)
  }
}

# IAM role for EventBridge Scheduler
resource "aws_iam_role" "eventbridge_scheduler_role" {
  name = "eventbridge-scheduler-role-${local.environment}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "scheduler.amazonaws.com"
        }
      }
    ]
  })
}

# IAM policy for EventBridge Scheduler
resource "aws_iam_role_policy" "eventbridge_scheduler_policy" {
  name = "eventbridge-scheduler-policy-${local.environment}"
  role = aws_iam_role.eventbridge_scheduler_role.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = "lambda:InvokeFunction"
        Resource = [for arn in values(local.lambda_function_arns) : arn if arn != null]
      }
    ]
  })
}

# Dynamic EventBridge Schedules
resource "aws_scheduler_schedule" "lambda_schedules" {
  # checkov:skip=CKV_AWS_297: "EventBridge Scheduler Schedule will use AWS managed keys"
  for_each = local.current_schedules

  name        = "${each.key}_schedule_${local.environment}"
  description = each.value.description
  state       = "ENABLED"

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression          = each.value.schedule
  schedule_expression_timezone = each.value.timezone

  target {
    arn      = local.lambda_function_arns[each.key]
    role_arn = aws_iam_role.eventbridge_scheduler_role.arn
  }
}

# Lambda function ARN mapping
locals {
  lambda_function_arns = {
    securityhub_critical_report = local.is-development ? aws_lambda_function.lambda_functions["securityhub_critical_report_development"].arn : (
      local.is-preproduction ? aws_lambda_function.lambda_functions["securityhub_critical_report_preproduction"].arn : (
        local.is-production ? aws_lambda_function.lambda_functions["securityhub_critical_report_production"].arn : null
    ))
    send_malware_scan_notification = local.is-development ? aws_lambda_function.lambda_functions["send_malware_scan_notification_development"].arn : (
      local.is-production ? aws_lambda_function.lambda_functions["send_malware_scan_notification_production"].arn : null
    )
    securityhub_monthly_report = local.is-development ? aws_lambda_function.lambda_functions["securityhub_monthly_report_development"].arn : (
      local.is-preproduction ? aws_lambda_function.lambda_functions["securityhub_monthly_report_preproduction"].arn : (
        local.is-production ? aws_lambda_function.lambda_functions["securityhub_monthly_report_production"].arn : null
    ))
    suppress_securityhub_findings = local.is-development ? aws_lambda_function.lambda_functions["suppress_securityhub_findings_development"].arn : (
      local.is-preproduction ? aws_lambda_function.lambda_functions["suppress_securityhub_findings_preproduction"].arn : (
        local.is-production ? aws_lambda_function.lambda_functions["suppress_securityhub_findings_production"].arn : null
    ))
    sync_ssm_to_waf = local.is-development ? aws_lambda_function.lambda_functions["sync_ssm_to_waf_development"].arn : (
      local.is-preproduction ? aws_lambda_function.lambda_functions["sync_ssm_to_waf_preproduction"].arn : (
        local.is-production ? aws_lambda_function.lambda_functions["sync_ssm_to_waf_production"].arn : null
    ))
    ssm_patch_notification = local.is-development ? aws_lambda_function.lambda_functions["ssm_patch_notification_development"].arn : (
      local.is-preproduction ? aws_lambda_function.lambda_functions["ssm_patch_notification_preproduction"].arn : (
        local.is-production ? aws_lambda_function.lambda_functions["ssm_patch_notification_production"].arn : null
    ))
    check_internal_certificate_expiration = local.is-development ? aws_lambda_function.lambda_functions["check_internal_certificate_expiration_development"].arn : (
      local.is-preproduction ? aws_lambda_function.lambda_functions["check_internal_certificate_expiration_preproduction"].arn : (
        local.is-production ? aws_lambda_function.lambda_functions["check_internal_certificate_expiration_production"].arn : null
    ))
    wam_waf_analysis = local.is-development ? aws_lambda_function.lambda_functions["wam_waf_analysis_development"].arn : (
      local.is-preproduction ? aws_lambda_function.lambda_functions["wam_waf_analysis_preproduction"].arn : null
    )
    #wam_waf_analysis = local.is-development ? aws_lambda_function.lambda_functions["wam_waf_analysis_development"].arn : (
    #  local.is-preproduction ? aws_lambda_function.lambda_functions["wam_waf_analysis_preproduction"].arn : (
    #    local.is-production ? aws_lambda_function.lambda_functions["wam_waf_analysis_production"].arn : null
    #))
    # check_elb_trt_alarm            = local.is-production ? aws_lambda_function.lambda_functions["check_elb_trt_alarm_production"].arn : null
    wam_waf_analysis_monthly       = local.is-development ? aws_lambda_function.lambda_functions["wam_waf_analysis_monthly_development"].arn : null
    send_cpu_graph                 = local.is-production ? aws_lambda_function.lambda_functions["send_cpu_graph_production"].arn : null
    start_malware_scanner          = local.is-production ? aws_lambda_function.lambda_functions["start_malware_scanner_production"].arn : null
    stop_malware_scanner           = local.is-production ? aws_lambda_function.lambda_functions["stop_malware_scanner_production"].arn : null
    start_malware_scanner2         = local.is-production ? aws_lambda_function.lambda_functions["start_malware_scanner_production"].arn : null
    stop_malware_scanner2          = local.is-production ? aws_lambda_function.lambda_functions["stop_malware_scanner_production"].arn : null
    disable_cpu_alarms             = local.is-production ? aws_lambda_function.lambda_functions["disable_cpu_alarm_production"].arn : null
    enable_cpu_alarms              = local.is-production ? aws_lambda_function.lambda_functions["enable_cpu_alarm_production"].arn : null
    disk_info_report               = local.is-production ? aws_lambda_function.lambda_functions["disk_info_report_production"].arn : null
    email_info_report              = local.is-production ? aws_lambda_function.lambda_functions["ppud_email_report_production"].arn : null
    ppud_elb_get_trt_data          = local.is-production ? aws_lambda_function.lambda_functions["ppud_elb_get_trt_data_production"].arn : null
    ppud_elb_calculate_trt_data    = local.is-production ? aws_lambda_function.lambda_functions["ppud_elb_calculate_trt_data_production"].arn : null
    ppud_elb_get_uptime_data       = local.is-production ? aws_lambda_function.lambda_functions["ppud_elb_get_uptime_data_production"].arn : null
    ppud_elb_calculate_uptime_data = local.is-production ? aws_lambda_function.lambda_functions["ppud_elb_calculate_uptime_data_production"].arn : null
    wam_web_traffic_analysis       = local.is-production ? aws_lambda_function.lambda_functions["wam_web_traffic_analysis_production"].arn : null
    ppud_elb_daily_trt_graph       = local.is-production ? aws_lambda_function.lambda_functions["ppud_elb_graph_trt_data_production"].arn : null
    wam_elb_daily_trt_graph        = local.is-production ? aws_lambda_function.lambda_functions["wam_elb_graph_trt_data_production"].arn : null
    # ppud_elb_daily_connections_graph = local.is-production ? aws_lambda_function.lambda_functions["ppud_elb_count_report_production"].arn : null
    # wam_elb_daily_connections_graph = local.is-production ? aws_lambda_function.lambda_functions["wam_elb_count_report_production"].arn : null
  }
}
