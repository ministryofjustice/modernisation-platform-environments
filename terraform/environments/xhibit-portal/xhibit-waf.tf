module "waf" {
  # v2.2.0 supports per-rule overrides so we can block CVE-2026-142748 without enabling blocking for the entire Windows rule group.
  source                   = "git::https://github.com/ministryofjustice/modernisation-platform-terraform-aws-waf?ref=c1bc86d18d582a1dbac6e573a6fb4dd81bf376e2" # v2.2.0
  enable_ddos_protection   = true
  ddos_rate_limit          = 3000
  block_non_uk_traffic     = true
  associated_resource_arns = [aws_lb.waf_lb.arn]

  providers = {
    aws                        = aws
    aws.modernisation-platform = aws.modernisation-platform
  }

  managed_rule_actions = {
    AWSManagedRulesKnownBadInputsRuleSet = false
    AWSManagedRulesCommonRuleSet         = false
    AWSManagedRulesSQLiRuleSet           = false
    AWSManagedRulesLinuxRuleSet          = false
    AWSManagedRulesAnonymousIpList       = false
    AWSManagedRulesBotControlRuleSet     = false
  }

  managed_rule_priorities = {
    AWSManagedRulesAnonymousIpList       = 10
    AWSManagedRulesKnownBadInputsRuleSet = 11
    AWSManagedRulesCommonRuleSet         = 12
    AWSManagedRulesSQLiRuleSet           = 13
    AWSManagedRulesLinuxRuleSet          = 14
    AWSManagedRulesBotControlRuleSet     = 15
  }

  # Temporary protection for CVE-2026-142748 while Windows patching is arranged.
  # Count the other Windows rules so this change only enforces the CVE rule.
  additional_managed_rules = [{
    name            = "AWSManagedRulesWindowsRuleSet"
    vendor_name     = "AWS"
    version         = "Version_2.7"
    priority        = 16
    override_action = "none"
    rule_action_overrides = {
      ASPNetDynamicCompilationRCE_URIPATH = "block"
      WindowsShellCommands_HEADER         = "count"
      WindowsShellCommands_QUERYARGUMENTS = "count"
      WindowsShellCommands_QUERYSTRING    = "count"
      WindowsShellCommands_URIPATH        = "count"
      WindowsShellCommands_BODY           = "count"
      PowerShellCommands_COOKIE           = "count"
      PowerShellCommands_QUERYARGUMENTS   = "count"
      PowerShellCommands_BODY             = "count"
    }
  }]

  core_logging_account_id = local.environment_management.account_ids["core-logging-production"]

  application_name = local.application_name
  tags             = local.tags

}

# WAF IP allow list for PRTG

resource "aws_wafv2_ip_set" "prtg_waf_ip_set" {
  name               = "prtg-waf-ip-set"
  scope              = "REGIONAL"
  ip_address_version = "IPV4"
  description        = "List of trusted IP Addresses allowing access via WAF"

  addresses = [
    "5.64.250.224/32",   // MP
    "35.176.93.186/32",  // MoJ Alpha VPN Gateway
    "66.155.16.61/32",   // SBEL Wifi
    "66.155.16.68/32",   // SBEL Wifi
    "86.16.40.31/32",    // ZP
    "90.247.105.163/32", // TM
    "92.236.109.133/32", // GD Wifi
    "100.44.12.86/32",   // MoJ Digital Wifi
    "128.77.75.64/26",   // MoJ Prisma VPN Gateway
    "172.10.10.188/32",  // V1 Digital Wifi
    "194.62.186.170/32"  // V1 VPN Gateway Proxies
  ]

  tags = merge(local.tags,
    { Name = lower(format("%s-prtg-waf-ip-set-%s", local.application_name, local.environment)) }
  )
}

# WebACL for PRTG
resource "aws_wafv2_web_acl" "prtg_web_acl" {
  # checkov:skip=CKV_AWS_192: "Ensure WAF prevents message lookup in Log4j2. See CVE-2021-44228 aka log4jshell"
  name        = "prtg-waf"
  scope       = "REGIONAL"
  description = "AWS WAF Web ACL for PRTG"

  default_action {
    block {}
  }

  # Evaluate the CVE mitigation before the terminating PRTG IP allow list.
  rule {
    name     = "AWSManagedRulesWindowsRuleSet"
    priority = 0

    override_action {
      none {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesWindowsRuleSet"
        vendor_name = "AWS"
        version     = "Version_2.7"

        rule_action_override {
          name = "ASPNetDynamicCompilationRCE_URIPATH"
          action_to_use {
            block {}
          }
        }

        dynamic "rule_action_override" {
          for_each = toset([
            "WindowsShellCommands_HEADER",
            "WindowsShellCommands_QUERYARGUMENTS",
            "WindowsShellCommands_QUERYSTRING",
            "WindowsShellCommands_URIPATH",
            "WindowsShellCommands_BODY",
            "PowerShellCommands_COOKIE",
            "PowerShellCommands_QUERYARGUMENTS",
            "PowerShellCommands_BODY",
          ])
          content {
            name = rule_action_override.value
            action_to_use {
              count {}
            }
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "prtg-waf-windows"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name = "prtg-waf-ip-list"

    priority = 1
    action {
      allow {}
    }

    statement {
      ip_set_reference_statement {
        arn = aws_wafv2_ip_set.prtg_waf_ip_set.arn
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "prtg-waf-ip-list"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "block-non-uk"
    priority = 2

    action {
      block {}
    }

    statement {
      not_statement {
        statement {
          geo_match_statement {
            country_codes = ["GB"]
          }
        }
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "prtg-waf-block-non-uk"
      sampled_requests_enabled   = true
    }
  }

  # AWS Managed Rule Group (in COUNT mode)
  rule {
    name     = "AWSManagedRulesKnownBadInputsRuleSet"
    priority = 10

    override_action {
      count {}
    }

    statement {
      managed_rule_group_statement {
        name        = "AWSManagedRulesKnownBadInputsRuleSet"
        vendor_name = "AWS"
      }
    }

    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "AWSManagedRulesKnownBadInputsRuleSet"
      sampled_requests_enabled   = true
    }
  }

  tags = merge(local.tags,
    { Name = lower(format("%s-prtg-waf-web-acl-%s", local.application_name, local.environment)) }
  )

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "prtg-waf"
    sampled_requests_enabled   = true
  }
}

# Create CloudWatch log group for PRTG
resource "aws_cloudwatch_log_group" "prtg_waf_logs" {
  # checkov:skip=CKV_AWS_158: "Ensure that CloudWatch Log Group is encrypted by KMS"
  name              = "aws-waf-logs-prtg-waf"
  retention_in_days = 365

  tags = merge(local.tags,
    { Name = lower(format("%s-prtg-waf-logs-%s", local.application_name, local.environment)) }
  )
}

# Send WebACL logs to CloudWatch
resource "aws_wafv2_web_acl_logging_configuration" "prtg_waf_logging" {
  log_destination_configs = [aws_cloudwatch_log_group.prtg_waf_logs.arn]
  resource_arn            = aws_wafv2_web_acl.prtg_web_acl.arn
}
