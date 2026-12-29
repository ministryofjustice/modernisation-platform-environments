locals {
  amg_identity_centre_teams = distinct(flatten([
    for tenant_name, tenant_config in local.environment_configuration_amg.tenant_configuration :
    lookup(tenant_config, "identity_centre_team", []) if tenant_name != "observability-platform"
  ]))

  amg_slack_channels = distinct(flatten([
    for tenant in local.environment_configuration_amg.tenant_configuration :
    [for channel in lookup(tenant, "slack_channels", []) : channel]
  ]))

  amg_pagerduty_services = distinct(flatten([
    for tenant in local.environment_configuration_amg.tenant_configuration :
    [for service in lookup(tenant, "pagerduty_services", []) : service]
  ]))

  amg_aws_accounts = distinct(flatten([
    for tenant_name, tenant_config in local.environment_configuration_amg.tenant_configuration : [
      for account_name, _ in lookup(tenant_config, "aws_accounts", {}) : account_name
    ]
  ]))
  all_account_ids = merge(
    local.environment_management.account_ids,
    local.nonmp_account_ids
  )
}

module "tenant_configuration" {
  for_each = local.environment_configuration_amg.tenant_configuration

  source = "./modules/observability-platform/tenant-configuration"

  providers = {
    aws.sso = aws.sso-readonly
  }

  environment_management = local.environment_management
  name                   = each.key
  identity_centre_team   = each.value.identity_centre_team
  aws_accounts           = each.value.aws_accounts
  all_account_ids        = local.all_account_ids
}
