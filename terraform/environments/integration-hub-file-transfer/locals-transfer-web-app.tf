locals {
  transfer_web_app_log_groups = {
    cloudfront = "${local.application_name}-${local.environment}-web-access"
    waf        = "aws-waf-logs-${local.application_name}-${local.environment}-web"
  }

  transfer_web_app_managed_rules = {
    AWSManagedRulesCommonRuleSet = {
      priority        = 1
      override_action = "none"
    }
    AWSManagedRulesKnownBadInputsRuleSet = {
      priority        = 2
      override_action = "none"
    }
    AWSManagedRulesAmazonIpReputationList = {
      priority        = 3
      override_action = "count"
    }
  }

  # GetGroupId does not reliably resolve groups by display name, so IDs are explicit here.
  transfer_iam_identity_center_groups = {
    azure-aws-sso-integration-hub = "1622e2b4-9011-7000-b2fc-87228b7308cd"
  }
}