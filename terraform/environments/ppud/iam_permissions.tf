#######################################################################
# Data Sources for S3 Buckets
#######################################################################

data "aws_s3_bucket" "infrastructure_buckets" {
  for_each = {
    for env_key, env_config in local.iam_environments : env_key => env_config.s3_bucket_names.infrastructure
    if env_config.condition
  }
  bucket = each.value
}

data "aws_s3_bucket" "log_file_buckets" {
  for_each = {
    for env_key, env_config in local.iam_environments : env_key => env_config.s3_bucket_names.log_files
    if env_config.condition
  }
  bucket = each.value
}

#######################################################################
# Dynamic IAM Roles, Policies and Attachments for Lambda Functions
#######################################################################

locals {
  # Role configurations with their associated policies
  lambda_role_configs = {
    invoke_ssm = {
      description = "Lambda Function Role for invoking SSM & powershell on EC2 instances"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "get_command_invocation",
        "invoke_ssm_powershell",
        "invoke_ssm_ec2_instances",
        "ec2_permissions",
        "lambda_invoke"
      ]
    }
    get_cloudwatch = {
      description = "Lambda Function Role for retrieving data and metrics from cloudwatch"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "get_cloudwatch_metrics",
        "invoke_ses",
        "get_data_s3",
        "get_ssm_parameter"        
      ]
      prod_policies = [
        "ec2_permissions"
      ]
      managed_policies = ["arn:aws:iam::aws:policy/CloudWatchFullAccessV2"]
    }
    get_securityhub_data = {
      description = "Lambda Function Role for retrieving security hub data"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "invoke_ses",
        "get_securityhub_data"
      ]
    }
    invoke_ses = {
      description = "Lambda Function Role for sending emails via SES"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "invoke_ses"
      ]
    }
    start_stop_ec2_instances = {
      description = "Lambda Function Role for starting and stopping an EC2 instance"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "start_stop_ec2_instances"
      ]
    }
    ssm_patch_notification = {
      description = "Lambda Function Role for sending SSM patch notifications via SES"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "invoke_ses",
        "ssm_patch_notification"
      ]
    }
    get_ses_logging = {
      description = "Lambda Function Role for SES logging"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "publish_to_sns",
        "put_data_s3"
      ]
    }
    get_elb_metrics = {
      description = "Lambda Function Role for retrieving ELB metrics from S3"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "get_data_s3",
        "get_cloudwatch_metrics"
      ]
      managed_policies = ["arn:aws:iam::aws:policy/CloudWatchFullAccessV2"]
    }
    get_certificate_expiry = {
      description = "Lambda Function Role for retrieving certificate expiration"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "publish_to_sns",
        "get_certificate_parameters",
        "get_cloudwatch_metrics",
        "list_certificate_expiry",
        "get_certificate_expiry"
      ]
    }
    sync_ssm_to_waf = {
      description = "Lambda Function Role for syncing SSM parameter stores to WAF ip sets"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "get_ssm_parameter",
        "list_waf_ipset",
        "update_waf_ipset"
      ]
    }
    check_elb_trt_alarm = {
      description = "Lambda Function Role for checking cloudwatch alarm and generating subsequent alerts"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "publish_to_sns",
        "describe_cloudwatch"
      ]
    }
    suppress_sechub_findings = {
      description = "Lambda Function Role for suppressing securityhub findings with a Compliance Status of NOT_AVAILABLE"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "publish_to_sns",
        "put_data_s3",
        "suppress_sechub_findings"
      ]
    }
    get_waf_web_acl = {
      description = "Lambda Function Role for retrieving and analysing waf web acl data"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "publish_to_sns",
        "send_logs_to_cloudwatch",
        "invoke_ses",
        "get_cloudwatch_metrics",
        "get_waf_web_acls",
        "list_waf_web_acls"
      ]
    }
    filter_waf_log_events = {
      description = "Lambda Function Role for retrieving and analysing waf log data"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "publish_to_sns",
        "send_logs_to_cloudwatch",
        "filter_waf_log_events",
        "get_data_s3",
        "get_cloudwatch_metrics"
      ]
    }
    file_server_analysis = {
      description = "Lambda Function Role for retrieving and analysing data from S3"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "publish_to_sns",
        "send_logs_to_cloudwatch",
        "invoke_ses",
        "get_data_s3"
      ]
    }
    rotate_ses_access_key = {
      description = "Lambda Function Role for rotating ses access key and secret key and then derive the new smtp password"
      policies = [
        "send_message_to_sqs",
        "sns_publish",
        "send_logs_to_cloudwatch",
        "publish_to_sns",
        "update_ses_access_key",
        "update_ses_secrets_value",
        "invoke_ssm_powershell",
        "ssm_send_command",
        "ssm_read_command",
        "ec2_permissions",
        "invoke_ses"
        # ssm_ec2_send_command is attached separately via aws_iam_role_policy_attachment.attach_ssm_ec2_send_command
      ]
    }
  }

  # Environment configurations
  # checkov:skip=CKV_SECRET_6: "Account keys are environment identifiers, not secrets"
  iam_environments = {
    development = {
      condition   = local.is-development
      account_key = "ppud-development" # checkov:skip=CKV_SECRET_6: "Environment identifier, not a secret"
      s3_bucket_names = {
        infrastructure = "moj-general-infrastructure-dev"
        log_files      = "moj-general-logs-dev"
      }
    }
    preproduction = {
      condition   = local.is-preproduction
      account_key = "ppud-preproduction" # checkov:skip=CKV_SECRET_6: "Environment identifier, not a secret"
      s3_bucket_names = {
        infrastructure = "moj-general-infrastructure-uat"
        log_files      = "moj-general-logs-uat"
      }
    }
    production = {
      condition   = local.is-production
      account_key = "ppud-production" # checkov:skip=CKV_SECRET_6: "Environment identifier, not a secret"
      s3_bucket_names = {
        infrastructure = "moj-general-infrastructure-prod"
        log_files      = "moj-general-logs-prod"
      }
    }
  }

  # Generate role instances for each environment
  lambda_role_instances = flatten([
    for role_key, role_config in local.lambda_role_configs : [
      for env_key, env_config in local.iam_environments : {
        key         = "${role_key}_${env_key}"
        role_key    = role_key
        env_key     = env_key
        role_config = role_config
        env_config  = env_config
      } if env_config.condition
    ]
  ])

  lambda_role_instances_map = {
    for instance in local.lambda_role_instances : instance.key => instance
  }
}

#######################################################################
# IAM Roles
#######################################################################

resource "aws_iam_role" "lambda_role_v2" {
  for_each = local.lambda_role_instances_map

  name = "PPUD_Lambda_Function_Role_${title(replace(each.value.role_key, "_", "_"))}_${title(each.value.env_key)}"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Action = "sts:AssumeRole"
      Effect = "Allow"
      Principal = {
        Service = "lambda.amazonaws.com"
      }
    }]
  })
}

#######################################################################
# IAM Policies
#######################################################################

# Create unique policies per environment
locals {
  unique_policies = {
    for combo in flatten([
      for env_key, env_config in local.iam_environments : [
        for policy_name in [
          "send_message_to_sqs",
          "sns_publish",
          "send_logs_to_cloudwatch",
          "get_cloudwatch_metrics",
          "invoke_ses",
          "start_stop_ec2_instances",
          "ssm_patch_notification",
          "publish_to_sns",
          "get_command_invocation",
          "invoke_ssm_powershell",
          "invoke_ssm_ec2_instances",
          "lambda_invoke",
          "get_securityhub_data",
          "get_data_s3",
          "put_data_s3",
          "ec2_permissions",
          "get_certificate_expiry",
          "list_certificate_expiry",
          "get_certificate_parameters",
          "get_ssm_parameter",
          "update_waf_ipset",
          "list_waf_ipset",
          "describe_cloudwatch",
          "suppress_sechub_findings",
          "get_waf_web_acls",
          "list_waf_web_acls",
          "filter_waf_log_events",
          "update_ses_access_key",
          "update_ses_secrets_value",
          "ssm_send_command",
          "ssm_read_command"
          ] : {
          key         = "${policy_name}_${env_key}"
          policy_name = policy_name
          env_key     = env_key
          env_config  = env_config
        } if env_config.condition
      ]
    ]) : combo.key => combo
  }
}

resource "aws_iam_policy" "lambda_policies_v2" {
  for_each = local.unique_policies

  name        = "aws_iam_policy_${each.value.policy_name}_${each.value.env_key}_v2"
  path        = "/"
  description = "Lambda policy for ${each.value.policy_name} in ${each.value.env_key} environment"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      each.value.policy_name == "send_message_to_sqs" ? {
        Effect   = "Allow"
        Action   = ["sqs:SendMessage", "sqs:ChangeMessageVisibility", "sqs:DeleteMessage", "sqs:GetQueueAttributes", "sqs:GetQueueUrl", "sqs:ListQueueTags", "sqs:ReceiveMessage"]
        Resource = ["arn:aws:sqs:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "sns_publish" ? {
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = ["arn:aws:sns:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "send_logs_to_cloudwatch" ? {
        Effect   = "Allow"
        Action   = ["logs:CreateLogGroup", "logs:CreateLogStream", "logs:PutLogEvents"]
        Resource = ["arn:aws:logs:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "get_cloudwatch_metrics" ? { ## Tighten this down at a later date
        Effect   = "Allow"
        Action   = ["cloudwatch:*"]
        Resource = ["arn:aws:cloudwatch:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "invoke_ses" ? {
        Effect   = "Allow"
        Action   = ["ses:*"]
        Resource = ["arn:aws:ses:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "start_stop_ec2_instances" ? {
        Effect   = "Allow"
        Action   = ["ec2:DescribeInstances", "ec2:StartInstances", "ec2:StopInstances"]
        Resource = ["*"]
        } : each.value.policy_name == "ssm_patch_notification" ? {
        Effect   = "Allow"
        Action   = ["ssm:DescribeMaintenanceWindows", "ssm:DescribeMaintenanceWindowExecutions", "ssm:DescribeMaintenanceWindowExecutionTasks"]
        Resource = ["*"]
        } : each.value.policy_name == "publish_to_sns" ? {
        Effect   = "Allow"
        Action   = ["sns:Publish"]
        Resource = ["arn:aws:sns:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "get_command_invocation" ? {
        Effect   = "Allow"
        Action   = ["ssm:GetCommandInvocation"]
        Resource = ["*"]
        } : each.value.policy_name == "invoke_ssm_powershell" ? {
        Effect   = "Allow"
        Action   = ["ssm:SendCommand"]
        Resource = ["arn:aws:ssm:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*", "arn:aws:ssm:eu-west-2::document/AWS-RunPowerShellScript"]
        } : each.value.policy_name == "invoke_ssm_ec2_instances" ? {
        Effect   = "Allow"
        Action   = ["ssm:SendCommand"]
        Resource = ["arn:aws:ec2:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:instance/*"]
        } : each.value.policy_name == "lambda_invoke" ? {
        Effect   = "Allow"
        Action   = ["lambda:InvokeAsync", "lambda:InvokeFunction"]
        Resource = ["arn:aws:lambda:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "get_securityhub_data" ? {
        Effect   = "Allow"
        Action   = ["securityhub:*"]
        Resource = ["arn:aws:securityhub:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "get_data_s3" ? {
        Effect   = "Allow"
        Action   = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket"]
        Resource = [data.aws_s3_bucket.infrastructure_buckets[each.value.env_key].arn, "${data.aws_s3_bucket.infrastructure_buckets[each.value.env_key].arn}/*"]
        } : each.value.policy_name == "put_data_s3" ? {
        Effect   = "Allow"
        Action   = ["s3:PutObject", "s3:PutObjectAcl", "s3:ListBucket"]
        Resource = [data.aws_s3_bucket.log_file_buckets[each.value.env_key].arn, "${data.aws_s3_bucket.log_file_buckets[each.value.env_key].arn}/*"]
        } : each.value.policy_name == "ec2_permissions" ? {
        Effect   = "Allow"
        Action   = ["ec2:CreateNetworkInterface", "ec2:DescribeNetworkInterfaces", "ec2:DescribeInstances"]
        Resource = ["*"]
        } : each.value.policy_name == "get_ssm_parameter" ? {
        Effect   = "Allow"
        Action   = ["ssm:GetParameter"]
        Resource = ["arn:aws:ssm:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "list_waf_ipset" ? {
        Effect   = "Allow"
        Action   = ["wafv2:ListIPSets"]
        Resource = ["*"]
        } : each.value.policy_name == "update_waf_ipset" ? {
        Effect   = "Allow"
        Action   = ["wafv2:GetIPSet", "wafv2:UpdateIPSet"]
        Resource = ["arn:aws:wafv2:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "describe_cloudwatch" ? {
        Effect   = "Allow"
        Action   = ["cloudwatch:DescribeAlarms"]
        Resource = ["*"]
        } : each.value.policy_name == "suppress_sechub_findings" ? {
        Effect   = "Allow"
        Action   = ["securityhub:GetFindings", "securityhub:BatchUpdateFindings"]
        Resource = ["arn:aws:securityhub:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "get_certificate_parameters" ? {
        Effect   = "Allow"
        Action   = ["ssm:GetParametersByPath", "ssm:GetParameter"]
        Resource = ["arn:aws:ssm:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:parameter/certificates/*"]
        } : each.value.policy_name == "get_certificate_expiry" ? {
        Effect   = "Allow"
        Action   = ["acm:DescribeCertificate", "acm:GetCertificate", "acm:ListTagsForCertificate"]
        Resource = ["arn:aws:acm:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:certificate/*"]
        } : each.value.policy_name == "list_certificate_expiry" ? {
        Effect   = "Allow"
        Action   = ["acm:ListCertificates"]
        Resource = ["*"]
        } : each.value.policy_name == "list_waf_web_acls" ? {
        Effect   = "Allow"
        Action   = ["wafv2:ListWebACLs"]
        Resource = ["*"]
        } : each.value.policy_name == "get_waf_web_acls" ? {
        Effect   = "Allow"
        Action   = ["wafv2:GetWebACL"]
        Resource = ["arn:aws:wafv2:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "filter_waf_log_events" ? {
        Effect   = "Allow"
        Action   = ["logs:FilterLogEvents"]
        Resource = ["arn:aws:logs:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:*"]
        } : each.value.policy_name == "update_ses_access_key" ? {
        Effect   = "Allow"
        Action   = ["iam:CreateAccessKey", "iam:DeleteAccessKey", "iam:ListAccessKeys", "iam:UpdateAccessKey"]
        Resource = ["arn:aws:iam::${local.environment_management.account_ids[each.value.env_config.account_key]}:user/${local.ses_iam_user}"]
        } : each.value.policy_name == "update_ses_secrets_value" ? {
        Effect   = "Allow"
        Action   = ["secretsmanager:GetSecretValue", "secretsmanager:PutSecretValue", "secretsmanager:UpdateSecret"]
        Resource = ["arn:aws:secretsmanager:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:secret:${local.ses_secret_name}-*"]
        } : each.value.policy_name == "ssm_send_command" ? {
        Effect   = "Allow"
        Action   = ["ssm:SendCommand"]
        Resource = ["arn:aws:ssm:eu-west-2:${local.environment_management.account_ids[each.value.env_config.account_key]}:command/*"]
        } : each.value.policy_name == "ssm_read_command" ? {
        Effect   = "Allow"
        Action   = ["ssm:GetCommandInvocation", "ssm:ListCommandInvocations", "ssm:ListCommands"]
        Resource = ["*"]
        } : {
        Effect   = "Deny" # Fallback deny for any unexpected policy names
        Action   = ["*"]
        Resource = ["*"]
      }
    ]
  })
}

# Separate statement for this IAM policy due to the condition reference

resource "aws_iam_policy" "ssm_ec2_send_command" {
  for_each = {
    for env_key, env_config in local.iam_environments : env_key => env_config
    if env_config.condition
  }

  name        = "aws_iam_policy_ssm_ec2_send_command_${each.key}_v2"
  path        = "/"
  description = "Lambda policy for ssm_ec2_send_command in ${each.key} environment"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["ec2:DescribeInstances"]
        Resource = "*"
      },
      {
        Effect   = "Allow"
        Action   = ["ssm:SendCommand"]
        Resource = ["arn:aws:ec2:eu-west-2:${local.environment_management.account_ids[each.value.account_key]}:instance/*"]
        Condition = {
          StringEquals = {
            "ssm:resourceTag/role" = [
              "ses_web_config",
              "ses_tfs_config",
              "ses_sql_config"
            ]
          }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["ssm:SendCommand"]
        Resource = ["arn:aws:ec2:eu-west-2:${local.environment_management.account_ids[each.value.account_key]}:instance/*"]
        Condition = {
          StringEquals = {
            "ssm:resourceTag/ses_service_restart" = [
              "PPUDAutomatedProcessManagerTEST",
              "PPUDAutomatedProcessManagerUAT"
            ]
          }
        }
      },
      {
        Effect   = "Allow"
        Action   = ["ssm:SendCommand"]
        Resource = ["arn:aws:ec2:eu-west-2:${local.environment_management.account_ids[each.value.account_key]}:instance/*"]
        Condition = {
          StringEquals = {
            "ssm:resourceTag/test_role" = "ses_test_config"
          }
        }
      }
    ]
  })
}

#######################################################################
# IAM Role Policy Attachments
#######################################################################

resource "aws_iam_role_policy_attachment" "attach_lambda_policies_v2" {
  for_each = {
    for combo in flatten([
      for role_key, role_instance in local.lambda_role_instances_map : concat(
        [
          for policy in role_instance.role_config.policies : {
            key        = "${role_key}_${policy}"
            role_key   = role_key
            policy_key = "${policy}_${role_instance.env_key}"
          }
        ],
        role_instance.env_key == "production" ? [
          for policy in try(role_instance.role_config.prod_policies, []) : {
            key        = "${role_key}_${policy}"
            role_key   = role_key
            policy_key = "${policy}_${role_instance.env_key}"
          }
        ] : []
      )
    ]) : combo.key => combo
  }

  role       = aws_iam_role.lambda_role_v2[each.value.role_key].name
  policy_arn = aws_iam_policy.lambda_policies_v2[each.value.policy_key].arn
}

resource "aws_iam_role_policy_attachment" "attach_ssm_ec2_send_command" {
  for_each = {
    for role_key, role_instance in local.lambda_role_instances_map : role_key => role_instance
    if role_instance.role_key == "rotate_ses_access_key"
  }

  role       = aws_iam_role.lambda_role_v2[each.key].name
  policy_arn = aws_iam_policy.ssm_ec2_send_command[each.value.env_key].arn
}

# Managed policy attachments
resource "aws_iam_role_policy_attachment" "attach_managed_policies_v2" {
  for_each = {
    for combo in flatten([
      for role_key, role_instance in local.lambda_role_instances_map : [
        for policy in try(role_instance.role_config.managed_policies, []) : {
          key        = "${role_key}_managed_${replace(policy, "/[^a-zA-Z0-9]/", "_")}"
          role_key   = role_key
          policy_arn = policy
        }
      ]
    ]) : combo.key => combo
  }

  role       = aws_iam_role.lambda_role_v2[each.value.role_key].name
  policy_arn = each.value.policy_arn
}

# VPC policy attachments (production only)
resource "aws_iam_role_policy_attachment" "attach_vpc_policies_v2" {
  for_each = {
    for role_key, role_instance in local.lambda_role_instances_map : role_key => role_instance
    if role_instance.env_key == "production"
  }

  role       = aws_iam_role.lambda_role_v2[each.key].name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AWSLambdaVPCAccessExecutionRole"
}
