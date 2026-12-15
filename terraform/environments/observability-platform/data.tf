data "aws_secretsmanager_secret_version" "grafana_api_key" {
  secret_id = "grafana/api-key"
}

data "aws_ssoadmin_instances" "main" {
  provider = aws.sso-readonly
}

data "aws_identitystore_groups" "main" {
  provider = aws.sso-readonly

  identity_store_id = tolist(data.aws_ssoadmin_instances.main.identity_store_ids)[0]
}

locals {
  # AWS v6 removed filter; ListGroups retains compatibility with the read-only SSO role.
  amg_identity_centre_group_ids = {
    for group in data.aws_identitystore_groups.main.groups : group.display_name => group.group_id
  }
}

data "aws_secretsmanager_secret_version" "github_app_id" {
  secret_id = "grafana/data-sources/github-app-id"
}

data "aws_secretsmanager_secret_version" "github_app_installation_id" {
  secret_id = "grafana/data-sources/github-app-installation-id"
}

data "aws_secretsmanager_secret_version" "github_app_private_key" {
  secret_id = "grafana/data-sources/github-app-private-key"
}


data "aws_secretsmanager_secret_version" "grafana_cloud_access_policy_token" {
  secret_id = "grafana-cloud/terraform-access-policy-token"
}

data "aws_secretsmanager_secret_version" "grafana_cloud_github_oauth_client_id" {
  secret_id  = aws_secretsmanager_secret.grafana_cloud_github_oauth_client_id.id
  depends_on = [aws_secretsmanager_secret_version.grafana_cloud_github_oauth_client_id]
}

data "aws_secretsmanager_secret_version" "grafana_cloud_github_oauth_client_secret" {
  secret_id  = aws_secretsmanager_secret.grafana_cloud_github_oauth_client_secret.id
  depends_on = [aws_secretsmanager_secret_version.grafana_cloud_github_oauth_client_secret]
}
