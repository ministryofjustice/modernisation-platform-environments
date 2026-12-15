module "artifactory_keys_secret" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  source = "git::https://github.com/terraform-aws-modules/terraform-aws-secrets-manager.git?ref=f3d3da1c801816563080065c5f37f212c8dee444" # v2.2.0

  name       = "${local.component_name}/artifactory-keys"
  kms_key_id = module.kms_key[0].key_arn
  secret_string = jsonencode({
    "master-key" = "CHANGEME"
    "join-key"   = "CHANGEME"
  })
  ignore_secret_changes = true

  tags = merge(
    local.tags,
    { "credential-expiration" = "none" }
  )
}

module "artifactory_database_secret" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  source = "git::https://github.com/terraform-aws-modules/terraform-aws-secrets-manager.git?ref=f3d3da1c801816563080065c5f37f212c8dee444" # v2.2.0

  name       = "${local.component_name}/artifactory-database"
  kms_key_id = module.kms_key[0].key_arn
  secret_string = jsonencode({
    "postgres-password"    = "CHANGEME"
    "artifactory-password" = "CHANGEME"
  })
  ignore_secret_changes = true

  tags = merge(
    local.tags,
    { "credential-expiration" = "none" }
  )
}

module "cloud_platform_eso_iam_role" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  source = "git::https://github.com/terraform-aws-modules/terraform-aws-iam.git//modules/iam-role-for-service-accounts?ref=82afc6ce4a44b5e97ad00c10d7909c887078f07d" # v6.11.0

  name            = "${local.component_name}-cloud-platform-eso"
  use_name_prefix = false

  oidc_providers = {
    cloud_platform = {
      provider_arn               = data.aws_iam_openid_connect_provider.cloud_platform[0].arn
      namespace_service_accounts = ["${local.registry_namespace}:${local.component_name}-eso"]
    }
  }

  create_inline_policy = true
  inline_policy_permissions = {
    KMSAccess = {
      effect    = "Allow"
      actions   = ["kms:Decrypt"]
      resources = [module.kms_key[0].key_arn]
    }
    SecretsManagerAccess = {
      effect  = "Allow"
      actions = ["secretsmanager:GetSecretValue"]
      resources = [
        module.artifactory_keys_secret[0].secret_arn,
        module.artifactory_database_secret[0].secret_arn,
      ]
    }
  }
}
