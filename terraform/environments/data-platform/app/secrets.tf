module "app_secrets" {
  source = "git::https://github.com/terraform-aws-modules/terraform-aws-secrets-manager.git?ref=d03382d3ec9c12b849fbbe35b770eaa047f7bbea" # v2.1.0

  name       = "${local.component_name}/secrets"
  kms_key_id = data.aws_kms_key.secrets_manager_common.arn

  secret_string = jsonencode(merge(
    {
      azure_authority                           = "CHANGEME"
      azure_client_id                           = "CHANGEME"
      azure_client_secret                       = "CHANGEME"
      field_encryption_key                      = "CHANGEME"
      notify_api_key                            = "CHANGEME"
      notify_project_member_added_template_id   = "CHANGEME"
      notify_project_member_removed_template_id = "CHANGEME"
      notify_budget_alert_template_id           = "CHANGEME"
      notify_budget_limit_hit_template_id       = "CHANGEME"
      notify_model_deprecation_template_id      = "CHANGEME"
      secret_key                                = random_password.app_secrets.result
      sentry_dsn                                = "CHANGEME"
    },
    local.environment_configuration.app_e2e_auth_enabled ? {
      e2e_auth_token = "CHANGEME"
      e2e_user_email = "CHANGEME"
    } : {}
  ))
  ignore_secret_changes = true
}

module "app_rds_credentials" {
  source = "git::https://github.com/terraform-aws-modules/terraform-aws-secrets-manager.git?ref=d03382d3ec9c12b849fbbe35b770eaa047f7bbea" # v2.1.0

  name       = "${local.component_name}/rds"
  kms_key_id = data.aws_kms_key.secrets_manager_common.arn

  secret_string = jsonencode({
    username = module.app_rds.db_instance_username
    password = random_password.app_rds.result
    host     = module.app_rds.db_instance_address
    port     = tostring(module.app_rds.db_instance_port)
    dbname   = module.app_rds.db_instance_name
  })
}
