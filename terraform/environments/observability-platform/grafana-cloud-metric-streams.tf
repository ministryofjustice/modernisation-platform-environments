# Credentials for the tenant module's CloudWatch metric streams (grafana_cloud.metric_streams).
#
# Firehose delivers CloudWatch metrics to Grafana Cloud with an access key of
# '<Prometheus instance ID>:<metrics:write access policy token>'. For each opted-in account
# (`metric_streams_enabled` in the Grafana Cloud tenant configuration) this creates a metrics:write
# access policy and token for the stack, and stores the key in the `grafana-cloud/metric-streams/<account ID>`
# secret, encrypted with a customer managed KMS key and readable by the account's Terraform role, as the
# tenant module reads the secret at plan time.
#
# The token is held in this workspace's state, so it has an expiry and is not rotated automatically:
# replace it by tainting the token before the expiry (see the output below for how to wire up the tenant).

locals {
  gc_metric_streams_accounts = {
    for account_name, account in local.gc_accounts :
    account_name => local.all_account_ids[account_name] if account.metric_streams_enabled
  }

  # The roles Terraform runs as in a tenant account: apply assumes MemberInfrastructureAccess, while plan
  # runs directly as github-actions-plan. The tenant module reads the secret at plan and apply time.
  gc_metric_streams_reader_arns = {
    for account_name, account_id in local.gc_metric_streams_accounts :
    account_name => [
      "arn:aws:iam::${account_id}:role/MemberInfrastructureAccess",
      "arn:aws:iam::${account_id}:role/github-actions-plan",
    ]
  }

  # Trial tokens expire; set a new date when replacing one.
  gc_metric_streams_token_expiry = "2027-03-31T00:00:00Z"
}

resource "grafana_cloud_access_policy" "gc_metric_streams" {
  for_each = local.gc_metric_streams_accounts
  provider = grafana.cloud

  name         = "${grafana_cloud_stack.observability_platform.slug}-${each.key}-metric-streams"
  display_name = "Metric streams for ${each.key} (${grafana_cloud_stack.observability_platform.slug})"
  region       = grafana_cloud_stack.observability_platform.region_slug
  scopes       = ["metrics:write"]

  realm {
    type       = "stack"
    identifier = grafana_cloud_stack.observability_platform.id
  }
}

resource "grafana_cloud_access_policy_token" "gc_metric_streams" {
  for_each = local.gc_metric_streams_accounts
  provider = grafana.cloud

  name             = "${grafana_cloud_stack.observability_platform.slug}-${each.key}-metric-streams"
  display_name     = "Metric streams for ${each.key} (${grafana_cloud_stack.observability_platform.slug})"
  region           = grafana_cloud_access_policy.gc_metric_streams[each.key].region
  access_policy_id = grafana_cloud_access_policy.gc_metric_streams[each.key].policy_id
  expires_at       = local.gc_metric_streams_token_expiry
}

data "aws_iam_policy_document" "gc_metric_streams_kms" {
  for_each = local.gc_metric_streams_accounts

  statement {
    sid       = "EnableAccountAdministration"
    effect    = "Allow"
    actions   = ["kms:*"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }

  statement {
    sid       = "AllowTenantTerraformToDecrypt"
    effect    = "Allow"
    actions   = ["kms:Decrypt", "kms:DescribeKey"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${each.value}:root"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = local.gc_metric_streams_reader_arns[each.key]
    }

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["secretsmanager.${data.aws_region.current.name}.amazonaws.com"]
    }
  }
}

resource "aws_kms_key" "gc_metric_streams" {
  for_each = local.gc_metric_streams_accounts

  description         = "Encrypts the Grafana Cloud metric streams access key for ${each.key}"
  enable_key_rotation = true
  policy              = data.aws_iam_policy_document.gc_metric_streams_kms[each.key].json
}

resource "aws_kms_alias" "gc_metric_streams" {
  for_each = local.gc_metric_streams_accounts

  name          = "alias/grafana-cloud-metric-streams-${each.key}"
  target_key_id = aws_kms_key.gc_metric_streams[each.key].key_id
}

resource "aws_secretsmanager_secret" "gc_metric_streams" {
  #checkov:skip=CKV2_AWS_57:The key is a Grafana Cloud access policy token with an expiry, replaced by Terraform rather than rotated in place
  for_each = local.gc_metric_streams_accounts

  # The -v2 suffix avoids the name of a secret still scheduled for deletion.
  name       = "grafana-cloud/metric-streams/${each.value}-v2"
  kms_key_id = aws_kms_key.gc_metric_streams[each.key].arn
  tags       = local.tags

  # The key is recreated from the access policy token, so a destroy must not block re-creation (dev trial)
  recovery_window_in_days = 0
}

resource "aws_secretsmanager_secret_version" "gc_metric_streams" {
  for_each = local.gc_metric_streams_accounts

  secret_id     = aws_secretsmanager_secret.gc_metric_streams[each.key].id
  secret_string = "${grafana_cloud_stack.observability_platform.prometheus_user_id}:${grafana_cloud_access_policy_token.gc_metric_streams[each.key].token}"
}

data "aws_iam_policy_document" "gc_metric_streams_secret" {
  for_each = local.gc_metric_streams_accounts

  statement {
    sid       = "AllowTenantTerraformToReadAccessKey"
    effect    = "Allow"
    actions   = ["secretsmanager:GetSecretValue", "secretsmanager:DescribeSecret"]
    resources = ["*"]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${each.value}:root"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = local.gc_metric_streams_reader_arns[each.key]
    }
  }
}

resource "aws_secretsmanager_secret_policy" "gc_metric_streams" {
  for_each = local.gc_metric_streams_accounts

  secret_arn = aws_secretsmanager_secret.gc_metric_streams[each.key].arn
  policy     = data.aws_iam_policy_document.gc_metric_streams_secret[each.key].json
}

output "grafana_cloud_metric_streams" {
  description = "Per-account values for the tenant module's grafana_cloud.metric_streams, keyed by tenant AWS account name. Derive ingest_url from the Prometheus remote write endpoint's Mimir cell: https://aws-metric-streams-<cell>.<domain>/aws-metrics/api/v1/push"
  # Account IDs come from the sensitive environment_management secret.
  sensitive = true
  value = {
    for account_name, account_id in local.gc_metric_streams_accounts : account_name => {
      account_id                       = account_id
      access_key_secret_arn            = aws_secretsmanager_secret.gc_metric_streams[account_name].arn
      prometheus_instance_id           = grafana_cloud_stack.observability_platform.prometheus_user_id
      prometheus_remote_write_endpoint = grafana_cloud_stack.observability_platform.prometheus_remote_write_endpoint
    }
  }
}
