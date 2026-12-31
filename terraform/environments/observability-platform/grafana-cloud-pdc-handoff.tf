# Read independent live metadata at plan time, before Terraform can dismantle
# the old writer. The handoff tag attests to the operator checks in the runbook.
data "aws_lambda_functions" "gc_pdc" {}

data "aws_lambda_function" "gc_pdc_legacy" {
  count         = contains(data.aws_lambda_functions.gc_pdc.function_names, local.gc_pdc_refresh_role) ? 1 : 0
  function_name = local.gc_pdc_refresh_role

  lifecycle {
    postcondition {
      condition     = self.reserved_concurrent_executions == 0 && lookup(self.tags, "pdc:handoff", "") == "reconciled"
      error_message = "Stop PDC enrolment, drain and freeze the rotator, reconcile journals and confirm handoff. See docs/grafana-cloud/pdc-token-rotation.md."
    }
  }
}

data "aws_secretsmanager_secrets" "gc_pdc" {
  filter {
    name   = "name"
    values = ["grafana-cloud/pdc/"]
  }
}

locals {
  gc_pdc_existing_secrets = {
    for name, id in local.gc_pdc_accounts : name => "grafana-cloud/pdc/${id}"
    # Always describe the exact secret for deployed agents, even if the
    # eventually consistent ListSecrets result has not caught up.
    if local.gc_accounts[name].pdc_agent_deployed || nonsensitive(contains(data.aws_secretsmanager_secrets.gc_pdc.names, "grafana-cloud/pdc/${id}"))
  }
}

# Legacy schedules were created outside Terraform. Do not import, rotate or
# cancel them during apply. A never-enrolled secret may have no rotation rules.
data "aws_secretsmanager_secret_rotation" "gc_pdc" {
  for_each  = local.gc_pdc_existing_secrets
  secret_id = each.value

  lifecycle {
    postcondition {
      condition     = self.rotation_enabled == false
      error_message = "Disable the external PDC rotation schedule for ${each.key} before handoff."
    }
  }
}

data "aws_secretsmanager_secret_versions" "gc_pdc" {
  for_each  = local.gc_pdc_existing_secrets
  secret_id = each.value

  lifecycle {
    postcondition {
      condition = (
        # An interrupted first issuance can leave an empty container before agent deployment.
        (!local.gc_accounts[each.key].pdc_agent_deployed && length(coalesce(self.versions, [])) == 0) ||
        length([for v in coalesce(self.versions, []) : v if contains(v.version_stages, "AWSCURRENT")]) == 1 &&
        alltrue([for v in coalesce(self.versions, []) :
          !contains(v.version_stages, "PDCBOOTSTRAP") &&
          (!contains(v.version_stages, "AWSPENDING") || contains(v.version_stages, "AWSCURRENT"))
        ])
      )
      error_message = "Reconcile missing current or unfinished bootstrap/rotation versions for ${each.key} before handoff."
    }
  }
}

moved {
  from = module.grafana_pdc_token_rotator["this"].aws_iam_role.lambda[0]
  to   = aws_iam_role.gc_pdc_refresh[0]
}

moved {
  from = aws_iam_policy.gc_pdc_rotator["this"]
  to   = aws_iam_policy.gc_pdc_refresh[0]
}

moved {
  from = module.grafana_pdc_token_rotator["this"].aws_iam_role_policy_attachment.additional_one[0]
  to   = aws_iam_role_policy_attachment.gc_pdc_refresh[0]
}

removed {
  from = terraform_data.gc_pdc_bootstrap
  lifecycle {
    destroy = false
  }
}

# Preserve the protected journal and encrypted credential containers for
# separately approved recovery/retention. Never schedule a key before its secret.
removed {
  from = aws_dynamodb_table.gc_pdc_rotation_state
  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_secretsmanager_secret.gc_pdc_rotator_credential
  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_kms_key.gc_pdc_rotator_credential
  lifecycle {
    destroy = false
  }
}

removed {
  from = aws_kms_alias.gc_pdc_rotator_credential
  lifecycle {
    destroy = false
  }
}
