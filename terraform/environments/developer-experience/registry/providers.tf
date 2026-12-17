provider "helm" {
  kubernetes {
    host                   = local.registry_enabled ? jsondecode(data.aws_secretsmanager_secret_version.cloud_platform[0].secret_string)["cluster_endpoint"] : null
    cluster_ca_certificate = local.registry_enabled ? base64decode(jsondecode(data.aws_secretsmanager_secret_version.cloud_platform[0].secret_string)["cluster_ca_certificate"]) : null
    token                  = local.registry_enabled ? data.aws_secretsmanager_secret_version.deploy_token[0].secret_string : null
  }
}
