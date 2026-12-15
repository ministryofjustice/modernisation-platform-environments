locals {
  registry_bootstrap_enabled = local.is-production && false
  registry_enabled           = local.is-production && false
  registry_ingress_enabled   = false
  registry_namespace         = "registry-prod"
  registry_sa                = "registry-artifactory"
}

module "kms_key" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  source = "git::https://github.com/terraform-aws-modules/terraform-aws-kms.git?ref=d25e459bd43d8d0bdff7c250ba6b237a12be7381" # v4.2.2

  aliases = [local.component_name]
}

module "cloud_platform_service_account_secret" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  source = "git::https://github.com/terraform-aws-modules/terraform-aws-secrets-manager.git?ref=f3d3da1c801816563080065c5f37f212c8dee444" # v2.2.0

  name                  = "${local.component_name}/cloud-platform-service-account"
  kms_key_id            = module.kms_key[0].key_arn
  secret_string         = "CHANGEME"
  ignore_secret_changes = true

  tags = merge(
    local.tags,
    { "credential-expiration" = "none" }
  )
}

data "aws_secretsmanager_secret_version" "cloud_platform" {
  count = local.registry_bootstrap_enabled || local.registry_enabled ? 1 : 0

  secret_id = "cloud-platform/live-1"
}

data "aws_secretsmanager_secret_version" "deploy_token" {
  count = local.registry_enabled ? 1 : 0

  secret_id = "registry/cloud-platform-service-account"
}

data "aws_iam_openid_connect_provider" "cloud_platform" {
  count = local.registry_bootstrap_enabled || local.registry_enabled ? 1 : 0

  url = jsondecode(data.aws_secretsmanager_secret_version.cloud_platform[0].secret_string)["cluster_oidc"]
}

provider "helm" {
  kubernetes {
    host                   = local.registry_enabled ? jsondecode(data.aws_secretsmanager_secret_version.cloud_platform[0].secret_string)["cluster_endpoint"] : null
    cluster_ca_certificate = local.registry_enabled ? base64decode(jsondecode(data.aws_secretsmanager_secret_version.cloud_platform[0].secret_string)["cluster_ca_certificate"]) : null
    token                  = local.registry_enabled ? data.aws_secretsmanager_secret_version.deploy_token[0].secret_string : null
  }
}

resource "helm_release" "registry" {
  count = local.registry_enabled ? 1 : 0

  name       = "registry"
  namespace  = local.registry_namespace
  repository = "https://charts.jfrog.io"
  chart      = "jfrog-platform"
  version    = "11.6.5"
  timeout    = 1200

  depends_on = [
    aws_iam_role_policy.registry_storage,
    aws_s3_bucket_policy.registry,
    aws_s3_bucket_public_access_block.registry,
    aws_s3_bucket_server_side_encryption_configuration.registry,
    aws_s3_bucket_versioning.registry,
  ]

  values = [templatefile("${path.module}/values.yaml.tftpl", {
    role_arn       = aws_iam_role.registry[0].arn
    bucket_name    = aws_s3_bucket.registry[0].bucket
    region         = data.aws_region.current.region
    enable_ingress = local.registry_ingress_enabled
  })]
}
