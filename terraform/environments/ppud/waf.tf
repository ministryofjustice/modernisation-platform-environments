#########################################################
# Web Application Firewall ACL, IP Sets & WAF Rule Groups
#########################################################

locals {
  # associated_load_balancers_arns = local.environment != "production" ? [aws_lb.WAM-ALB.arn] : []
  # associated_load_balancers_arns = local.is-development || local.is-preproduction ? [aws_lb.WAM-ALB.arn] : []
  associated_load_balancers_arns = local.is-development ? [aws_lb.WAM-ALB.arn, aws_lb.PPUD-ALB[0].arn] : local.is-preproduction ? [aws_lb.WAM-ALB.arn] : []
  # associated_load_balancers_arns = local.is-development || local.is-preproduction || local.is-production ? [aws_lb.WAM-ALB.arn] : []
}

module "waf" {
  # checkov:skip=CKV_TF_1: "Commit Hash requirement temporarily disabled"
  # checkov:skip=CKV_TF_2: "Version number tag requirement temporarily disabled"
  source                   = "git::https://github.com/ministryofjustice/modernisation-platform-terraform-aws-waf?ref=c1bc86d18d582a1dbac6e573a6fb4dd81bf376e2"
  web_acl_name             = "wam-acl"
  enable_ddos_protection   = true # Defaults to rule priority 2
  ddos_rate_limit          = 150
  block_non_uk_traffic     = true # Defaults to rule priority 3
  blocked_ip_rule_priority = 4
  associated_resource_arns = local.associated_load_balancers_arns

  providers = {
    aws                        = aws
    aws.modernisation-platform = aws.modernisation-platform
  }

  additional_managed_rules = [
    {
      arn             = aws_wafv2_rule_group.wam_waf_acl.arn
      override_action = "none" # respect the group's action (BLOCK). Use "count" to dry-run.
      priority        = 1      # unique; runs before managed rules at 10..15
    },
    {
      # CVE-2026-142748 (NemesIIS): AWS ships this rule in count mode in Version_2.7, so block it explicitly.
      name                  = "AWSManagedRulesWindowsRuleSet"
      vendor_name           = "AWS"
      version               = "Version_2.7"
      override_action       = "none"
      rule_action_overrides = { ASPNetDynamicCompilationRCE_URIPATH = "block" }
      priority              = 0 # before the NCSC allow list at priority 1, so allowed IPs are still checked
    }
  ]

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

  # AWSManagedRulesBotControlRuleSet configuration

  bot_control_inspection_level = "COMMON" # default; or "TARGETED"
  # bot_control_scope_down_cidrs = ["34.0.0.0/8"]    # optional; inspect only GCP traffic



  core_logging_account_id = local.environment_management.account_ids["core-logging-production"]

  application_name = local.application_name
  tags             = local.tags

}

# Custom WAF Rule Group

resource "aws_wafv2_rule_group" "wam_waf_acl" {
  name        = "custom-wam-waf-rule-group"
  description = "A custom rule group to include additional rules to the WAF ACL"
  scope       = "REGIONAL"
  capacity    = 10

  rule {
    name     = "allow-ncsc-ip-list"
    priority = 10
    action {
      allow {}
    }
    statement {
      ip_set_reference_statement {
        arn = aws_wafv2_ip_set.ncsc_waf_ip_set.arn
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "allow-ncsc-ip-list"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "allow-circle-ci-ip-list"
    priority = 20
    action {
      allow {}
    }
    statement {
      ip_set_reference_statement {
        arn = aws_wafv2_ip_set.circle_ci_waf_ip_set.arn
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "allow-circle-ci-ip-list"
      sampled_requests_enabled   = true
    }
  }

  rule {
    name     = "allow-wam-user-ip-list"
    priority = 30
    action {
      allow {}
    }
    statement {
      ip_set_reference_statement {
        arn = aws_wafv2_ip_set.wam_user_waf_ip_set.arn
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "allow-wam-user-ip-list"
      sampled_requests_enabled   = true
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "custom-wam-waf-rule-group"
    sampled_requests_enabled   = true
  }

  tags = merge(local.tags,
    { Name = lower(format("%s-custom-wam-waf-rule-group-%s", local.application_name, local.environment)) }
  )
}

# WAF IP Set for NCSC WebCheck & Detectify Public IP Addresses

data "aws_ssm_parameter" "ncsc_waf_ip_set" {
  name = "/waf/ncsc_waf_ip_set"
}

locals {
  ncsc_ip_addresses = [for ip in split(",", data.aws_ssm_parameter.ncsc_waf_ip_set.value) : trim(ip, " ")]
}

resource "aws_wafv2_ip_set" "ncsc_waf_ip_set" {
  # count              = (local.is-development || local.is-preproduction || local.is-production) ? 1 : 0
  name               = "ncsc-waf-ip-set"
  scope              = "REGIONAL"
  ip_address_version = "IPV4"
  description        = "List of trusted NCSC and Detectify IP Addresses allowing access via WAF"
  addresses          = local.ncsc_ip_addresses

  tags = merge(local.tags,
    { Name = lower(format("%s-ncsc-waf-ip-set-%s", local.application_name, local.environment)) }
  )
}

# WAF IP Set for Circle CI Public IP Addresses

data "aws_ssm_parameter" "circle_ci_waf_ip_set" {
  name = "/waf/circle_ci_waf_ip_set"
}

locals {
  circle_ci_ip_addresses = [for ip in split(",", data.aws_ssm_parameter.circle_ci_waf_ip_set.value) : trim(ip, " ")]
}

resource "aws_wafv2_ip_set" "circle_ci_waf_ip_set" {
  # count              = (local.is-development || local.is-preproduction || local.is-production) ? 1 : 0
  name               = "circle-ci-waf-ip-set"
  scope              = "REGIONAL"
  ip_address_version = "IPV4"
  description        = "List of trusted Circle CI IP Addresses allowing access via WAF"
  addresses          = local.circle_ci_ip_addresses

  tags = merge(local.tags,
    { Name = lower(format("%s-circle-ci-waf-ip-set-%s", local.application_name, local.environment)) }
  )
}

# WAF IP Set for WAM End User IP Addresses

data "aws_ssm_parameter" "wam_user_waf_ip_set" {
  name = "/waf/wam_user_waf_ip_set"
}

locals {
  wam_user_ip_addresses = [for ip in split(",", data.aws_ssm_parameter.wam_user_waf_ip_set.value) : trim(ip, " ")]
}

resource "aws_wafv2_ip_set" "wam_user_waf_ip_set" {
  # count              = (local.is-development || local.is-preproduction || local.is-production) ? 1 : 0
  name               = "wam-user-waf-ip-set"
  scope              = "REGIONAL"
  ip_address_version = "IPV4"
  description        = "List of trusted WAM user IP Addresses allowing access via WAF"
  addresses          = local.wam_user_ip_addresses

  tags = merge(local.tags,
    { Name = lower(format("%s-wam-user-waf-ip-set-%s", local.application_name, local.environment)) }
  )
}

