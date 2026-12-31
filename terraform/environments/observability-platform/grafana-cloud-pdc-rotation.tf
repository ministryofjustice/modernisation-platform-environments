# Use the API's signing policy ID, not the provider's composite region:ID.
resource "grafana_cloud_access_policy_rotating_token" "gc_pdc" {
  for_each = local.gc_pdc_accounts
  provider = grafana.cloud

  access_policy_id      = grafana_cloud_private_data_source_connect_network.account[each.key].pdc_network_id
  region                = grafana_cloud_private_data_source_connect_network.account[each.key].region
  name_prefix           = "${local.gc_pdc_network_names[each.key]}-pdc"
  expire_after          = local.gc_token_lifetime
  early_rotation_window = local.gc_rotation_window
  delete_on_destroy     = false

  depends_on = [
    data.aws_lambda_function.gc_pdc_legacy,
    data.aws_secretsmanager_secret_rotation.gc_pdc,
    data.aws_secretsmanager_secret_versions.gc_pdc,
  ]
}

resource "aws_secretsmanager_secret_version" "gc_pdc_token" {
  for_each = local.gc_pdc_accounts

  secret_id                = aws_secretsmanager_secret.gc_pdc_token[each.key].arn
  secret_string_wo         = grafana_cloud_access_policy_rotating_token.gc_pdc[each.key].token
  secret_string_wo_version = parseint(formatdate("YYYYMMDDhhmmss", grafana_cloud_access_policy_rotating_token.gc_pdc[each.key].expires_at), 10)

  # Leave stage promotion to PutSecretValue. Never restart onto an unexpected version.
  lifecycle {
    postcondition {
      condition     = contains(self.version_stages, "AWSCURRENT")
      error_message = "The managed PDC version for ${each.key} is not current. Reconcile staging before refreshing agents."
    }
  }

  depends_on = [aws_secretsmanager_secret_policy.gc_pdc_token]
}

locals {
  gc_pdc_agent_accounts = {
    for name, id in local.gc_pdc_accounts : name => id if local.gc_accounts[name].pdc_agent_deployed
  }
  gc_pdc_refresh_role = "grafana-pdc-token-rotator"
}

# The tenant roles trust this exact ARN. Narrow the existing attached policy
# before switching trust from Lambda to this account's apply runner.
resource "aws_iam_policy" "gc_pdc_refresh" {
  count = length(local.gc_pdc_agent_accounts) > 0 ? 1 : 0

  name = local.gc_pdc_refresh_role
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect   = "Allow"
      Action   = "sts:AssumeRole"
      Resource = "arn:aws:iam::*:role/grafana-pdc-agent-restarter"
      Condition = {
        StringEquals = { "aws:ResourceAccount" = values(local.gc_pdc_agent_accounts) }
      }
    }]
  })

  # The legacy description is immutable. Changing it would replace the attached policy.
  lifecycle {
    ignore_changes = [description]
  }
}

resource "aws_iam_role" "gc_pdc_refresh" {
  count = length(local.gc_pdc_agent_accounts) > 0 ? 1 : 0

  name = local.gc_pdc_refresh_role
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Action    = "sts:AssumeRole"
      Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/github-actions-apply" }
    }]
  })
  tags = local.tags

  depends_on = [aws_iam_policy.gc_pdc_refresh]
}

resource "aws_iam_role_policy_attachment" "gc_pdc_refresh" {
  count = length(local.gc_pdc_agent_accounts) > 0 ? 1 : 0

  role       = aws_iam_role.gc_pdc_refresh[0].name
  policy_arn = aws_iam_policy.gc_pdc_refresh[0].arn
}

# ECS reads the secret only at startup. The provider cannot force a deployment
# of a service owned by another root. A failed refresh taints only this marker.
resource "terraform_data" "gc_pdc_refresh" {
  for_each = local.gc_pdc_agent_accounts

  triggers_replace = aws_secretsmanager_secret_version.gc_pdc_token[each.key].version_id

  provisioner "local-exec" {
    command = "python3 \"${path.module}/contrib/refresh-pdc-agents.py\""
    environment = {
      PDC_OP_ROLE     = aws_iam_role.gc_pdc_refresh[0].arn
      PDC_TENANT_ROLE = "arn:aws:iam::${each.value}:role/grafana-pdc-agent-restarter"
    }
  }

  depends_on = [aws_iam_role_policy_attachment.gc_pdc_refresh]
}
