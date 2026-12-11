provider "grafana" {
  url  = "https://${module.managed_grafana.workspace_endpoint}"
  auth = data.aws_secretsmanager_secret_version.grafana_api_key.secret_string
}

provider "grafana" {
  alias                     = "cloud"
  cloud_access_policy_token = data.aws_secretsmanager_secret_version.grafana_cloud_access_policy_token.secret_string
}

provider "grafana" {
  alias = "stack"
  url   = grafana_cloud_stack.observability_platform.url
  auth  = grafana_cloud_stack_service_account_token.terraform.key
}

# The existing stack provider uses a Terraform-owned token whose key is in state.
# Git Sync instead uses an out-of-band token, read only for the current operation.
provider "grafana" {
  alias    = "git-sync"
  url      = grafana_cloud_stack.observability_platform.url
  stack_id = grafana_cloud_stack.observability_platform.id
  auth     = local.grafana_cloud_git_sync == null ? null : ephemeral.aws_secretsmanager_secret_version.grafana_cloud_git_sync_stack_api_token[0].secret_string
}

# Observability Platform GitHub App (also used by the GitHub data source); needs Organization > Members: read to resolve GitHub team slugs to IDs
provider "github" {
  owner = "ministryofjustice"
  app_auth {
    id              = data.aws_secretsmanager_secret_version.github_app_id.secret_string
    installation_id = data.aws_secretsmanager_secret_version.github_app_installation_id.secret_string
    pem_file        = data.aws_secretsmanager_secret_version.github_app_private_key.secret_string
  }
}
