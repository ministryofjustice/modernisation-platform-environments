# Exclude WAM ALB from shield
locals {
  # excluded_resource_arns = local.is-development || local.is-preproduction ? [aws_lb.WAM-ALB.arn] : []
  excluded_resource_arns = local.is-development ? [aws_lb.WAM-ALB.arn] : []
}

data "aws_shield_protection" "excluded" {
  for_each     = toset(local.excluded_resource_arns)
  resource_arn = each.key
}

module "shield" {
  source   = "../../modules/shield_advanced_v6"
  for_each = local.is-production ? { "build" = true } : {}
  providers = {
    aws.modernisation-platform = aws.modernisation-platform
  }
  application_name = local.application_name
  #excluded_protections = local.is-development || local.is-preproduction ? [for e in data.aws_shield_protection.excluded : e.id] : []
  #resources = local.is-development || local.is-preproduction ? {} : {
  excluded_protections = local.is-development ? [for e in data.aws_shield_protection.excluded : e.id] : []
  resources = local.is-development ? {} : {
    WAM-ALB = {
      action = "block"
      arn    = aws_lb.WAM-ALB.arn
    }
  }
  waf_acl_rules = {
    example = {
      "action"    = "block",
      "name"      = "DDoSprotection",
      "priority"  = 0,
      "threshold" = "2000"
    }
  }
  # CVE-2026-142748 (NemesIIS): AWS ships this rule in count mode in Version_2.7, so block it explicitly.
  managed_rule_groups = [
    {
      name                  = "AWSManagedRulesWindowsRuleSet"
      vendor_name           = "AWS"
      version               = "Version_2.7"
      priority              = 1
      rule_action_overrides = { ASPNetDynamicCompilationRCE_URIPATH = "block" }
    }
  ]
}

# Development and preproduction Firewall Manager ACLs are not managed by the shield module, so attach the rule set directly.
data "aws_wafv2_web_acl" "shield_fms" {
  count = local.is-production ? 0 : 1
  name  = local.shield_fms_web_acl_names[local.environment]
  scope = "REGIONAL"
}

resource "aws_wafv2_web_acl_rule_group_association" "shield_fms_windows" {
  count           = local.is-production ? 0 : 1
  rule_name       = "AWSManagedRulesWindowsRuleSet"
  priority        = 1
  web_acl_arn     = data.aws_wafv2_web_acl.shield_fms[0].arn
  override_action = "none"

  managed_rule_group {
    name        = "AWSManagedRulesWindowsRuleSet"
    vendor_name = "AWS"
    version     = "Version_2.7"

    rule_action_override {
      name = "ASPNetDynamicCompilationRCE_URIPATH"
      action_to_use {
        block {}
      }
    }
  }

  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "AWSManagedRulesWindowsRuleSet"
    sampled_requests_enabled   = true
  }
}