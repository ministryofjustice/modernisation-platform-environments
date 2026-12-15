locals {
  deploy_workspaces = try(local.application_data.accounts[local.environment].deploy_workspaces, false)

  # WorkSpaces users can come from application_variables.json, a Secrets Manager secret, or both (merged).
  workspace_users_secret_name   = try(local.application_data.accounts[local.environment].workspace_users_secret_name, "")
  create_workspace_users_secret = local.deploy_workspaces && local.workspace_users_secret_name != ""
  workspace_users_from_secret   = local.create_workspace_users_secret && try(local.application_data.accounts[local.environment].workspace_users_from_secret, false)

  workspace_users_json   = try(local.application_data.accounts[local.environment].workspace_users, {})
  workspace_users_secret = local.workspace_users_from_secret ? jsondecode(data.aws_secretsmanager_secret_version.workspace_users[0].secret_string) : {}

  # Usernames are not credentials; they're kept in a secret only to keep them out of this public repo.
  # nonsensitive() is required so they can drive for_each and keeps existing workspaces' plans unchanged.
  workspace_users = nonsensitive(merge(local.workspace_users_json, local.workspace_users_secret))
}
