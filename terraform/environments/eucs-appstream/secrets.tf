data "aws_secretsmanager_secret" "ad_connector_password" {
  count = local.deploy_workspaces ? 1 : 0
  name  = local.application_data.accounts[local.environment].ad_connector_secret_name
}

data "aws_secretsmanager_secret_version" "ad_connector_password" {
  count     = local.deploy_workspaces ? 1 : 0
  secret_id = data.aws_secretsmanager_secret.ad_connector_password[0].id
}

###############################################################################
# WorkSpaces users secret
#
# Terraform owns the secret container only. The value is a flat JSON map of
# workspace key => equip.local AD username, maintained in the console/CLI, e.g.
#   {"smith-j": "john.smith"}
# A secret_version resource is deliberately not managed here: if Terraform ever
# recreated it, the placeholder would overwrite the user list and destroy every
# workspace.
###############################################################################

resource "aws_secretsmanager_secret" "workspace_users" {
  #checkov:skip=CKV2_AWS_57: Holds a list of usernames, not a credential; rotation is not applicable
  count       = local.create_workspace_users_secret ? 1 : 0
  name        = local.workspace_users_secret_name
  description = "JSON map of WorkSpaces key to equip.local AD username. Each entry provisions one WorkSpace."
  kms_key_id  = data.aws_kms_key.general_shared.arn

  tags = local.tags
}

data "aws_secretsmanager_secret_version" "workspace_users" {
  count = local.workspace_users_from_secret ? 1 : 0
  # Referenced by name rather than resource ID so the value is read at plan time and can drive for_each.
  secret_id = local.workspace_users_secret_name

  lifecycle {
    postcondition {
      condition     = can(tomap(jsondecode(self.secret_string))) && alltrue([for v in values(jsondecode(self.secret_string)) : can(tostring(v)) && trimspace(tostring(v)) != ""])
      error_message = "Secret ${local.workspace_users_secret_name} must be a flat JSON object of workspace key => non-empty AD username, e.g. {\"smith-j\": \"john.smith\"}."
    }
    postcondition {
      condition     = length(jsondecode(self.secret_string)) > 0
      error_message = "Secret ${local.workspace_users_secret_name} is empty. Refusing to continue as this would destroy every secret-managed workspace. Set workspace_users_from_secret to false if this is intended."
    }
    postcondition {
      condition = alltrue([
        for k, v in jsondecode(self.secret_string) :
        !contains(keys(local.workspace_users_json), k) || local.workspace_users_json[k] == v
      ])
      error_message = "A key in secret ${local.workspace_users_secret_name} also exists in workspace_users in application_variables.json with a different username. Keys present in both must have identical values."
    }
  }
}
