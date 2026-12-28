locals {
  gc_ingest_enabled = local.environment == "production"
  gc_ingest_cluster = "container-platform-octo-nonlive"
  gc_ingest_secret  = "grafana-cloud/ingest/${local.gc_ingest_cluster}"
  gc_ingest_account = local.environment_management.account_ids[local.gc_ingest_cluster]

  # Match the Pod Identity role by condition so OP can apply before the role exists.
  gc_ingest_principal = { AWS = "arn:aws:iam::${local.gc_ingest_account}:root" }
  gc_ingest_role      = { "aws:PrincipalArn" = "arn:aws:iam::${local.gc_ingest_account}:role/${local.gc_ingest_cluster}-grafana-alloy" }
}

resource "grafana_cloud_access_policy" "cp3_ingest" {
  count    = local.gc_ingest_enabled ? 1 : 0
  provider = grafana.cloud

  name   = "${grafana_cloud_stack.observability_platform.slug}-${local.gc_ingest_cluster}-ingest"
  region = grafana_cloud_stack.observability_platform.region_slug
  # Scopes change in place and apply to the existing token. Alloy sends traces
  # through the OTLP gateway as this stack's instance ID; removing traces:write
  # stops trace ingestion without a CP3 change.
  scopes = ["metrics:write", "logs:write", "traces:write"]

  # The receiver may already be running when OP applies. Verify effective
  # permissions on every Tempo source before the existing token can write traces.
  depends_on = [data.http.gc_cp3_access]

  realm {
    type       = "stack"
    identifier = grafana_cloud_stack.observability_platform.id
  }

  lifecycle {
    precondition {
      condition     = grafana_cloud_stack.observability_platform.id == "1907875"
      error_message = "The OCTO non-live pilot must use the production Grafana Cloud stack."
    }
  }
}

resource "aws_kms_key" "cp3_ingest" {
  count = local.gc_ingest_enabled ? 1 : 0

  description         = "Grafana Cloud write credential for ${local.gc_ingest_cluster}"
  enable_key_rotation = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root" }
        Action    = "kms:*"
        Resource  = "*"
      },
      {
        Effect    = "Allow"
        Principal = local.gc_ingest_principal
        Action    = "kms:Decrypt"
        Resource  = "*"
        Condition = {
          ArnEquals    = local.gc_ingest_role
          StringEquals = { "kms:ViaService" = "secretsmanager.${data.aws_region.current.region}.amazonaws.com" }
          ArnLike = {
            "kms:EncryptionContext:SecretARN" = "arn:aws:secretsmanager:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:secret:${local.gc_ingest_secret}-??????"
          }
        }
      }
    ]
  })
}

resource "aws_secretsmanager_secret" "cp3_ingest" {
  count = local.gc_ingest_enabled ? 1 : 0

  name       = local.gc_ingest_secret
  kms_key_id = aws_kms_key.cp3_ingest[0].arn
  tags = {
    prometheus_user_id = tostring(grafana_cloud_stack.observability_platform.prometheus_user_id)
    logs_user_id       = tostring(grafana_cloud_stack.observability_platform.logs_user_id)
  }
}

resource "aws_secretsmanager_secret_policy" "cp3_ingest" {
  count = local.gc_ingest_enabled ? 1 : 0

  secret_arn          = aws_secretsmanager_secret.cp3_ingest[0].arn
  block_public_policy = true
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = local.gc_ingest_principal
      Action    = ["secretsmanager:DescribeSecret", "secretsmanager:GetSecretValue"]
      Resource  = aws_secretsmanager_secret.cp3_ingest[0].arn
      Condition = { ArnEquals = local.gc_ingest_role }
    }]
  })
}

# The rotating token is sensitive but persists in OP state. Leave the old
# credential valid until expiry so running Alloy pods can roll over.
resource "grafana_cloud_access_policy_rotating_token" "cp3_ingest" {
  count    = local.gc_ingest_enabled ? 1 : 0
  provider = grafana.cloud

  access_policy_id      = grafana_cloud_access_policy.cp3_ingest[0].policy_id
  region                = grafana_cloud_access_policy.cp3_ingest[0].region
  name_prefix           = "${local.gc_ingest_cluster}-alloy"
  expire_after          = local.gc_cp3_token_lifetime
  early_rotation_window = local.gc_cp3_rotation_window
  delete_on_destroy     = false
}

resource "aws_secretsmanager_secret_version" "cp3_ingest" {
  count = local.gc_ingest_enabled ? 1 : 0

  secret_id        = aws_secretsmanager_secret.cp3_ingest[0].arn
  secret_string_wo = grafana_cloud_access_policy_rotating_token.cp3_ingest[0].token
  # Grafana names each generation by its expiry. Advance the write-only
  # version with it and let Secrets Manager move AWSCURRENT and AWSPREVIOUS.
  secret_string_wo_version = parseint(formatdate("YYYYMMDDhhmmss", grafana_cloud_access_policy_rotating_token.cp3_ingest[0].expires_at), 10)

  depends_on = [aws_secretsmanager_secret_policy.cp3_ingest]
}

removed {
  from = terraform_data.cp3_ingest_bootstrap
  lifecycle {
    destroy = false
  }
}
