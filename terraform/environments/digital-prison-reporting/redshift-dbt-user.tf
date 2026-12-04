# TEMPORARY — delete once dbt uses one Redshift user per domain.
# Dev only. Passwordless: GitHub Actions gets temporary credentials with
# redshift:GetClusterCredentials. No static password is stored or set.
# Source-schema SELECT grants still belong with the transfer-component migrations.

locals {
  # Keyed so a second temporary user can be added without rewriting the resources.
  redshift_dbt_users = local.environment == "development" ? {
    datahub = "dbt_datahub"
  } : {}
}

resource "aws_secretsmanager_secret" "redshift_dbt_user" {
  #checkov:skip=CKV2_AWS_57: "Ignore - no password to rotate; user is passwordless and temporary"
  #checkov:skip=CKV_AWS_149: "Using KMS encryption via kms_key_id"
  for_each = local.redshift_dbt_users

  description = "TEMPORARY Redshift connect details for ${each.value} (IAM auth, no password)"
  name        = "${local.project}-redshift-${each.key}-dbt-secret-${local.environment}"
  kms_key_id  = aws_kms_key.redshift-kms-key.arn

  tags = merge(
    local.all_tags,
    {
      dpr-name          = "${local.project}-redshift-${each.key}-dbt-secret-${local.environment}"
      dpr-resource-type = "Secret"
      dpr-jira          = "temporary-dbt-user"
    }
  )
}

resource "aws_secretsmanager_secret_version" "redshift_dbt_user" {
  for_each = local.redshift_dbt_users

  secret_id = aws_secretsmanager_secret.redshift_dbt_user[each.key].id
  secret_string = jsonencode({
    username            = each.value
    auth                = "iam"
    engine              = "redshift"
    host                = module.datamart.cluster_endpoint
    port                = tostring(module.datamart.cluster_port)
    dbClusterIdentifier = module.datamart.cluster_identifier
    database            = module.datamart.cluster_database_name
  })
}

resource "aws_redshiftdata_statement" "create_dbt_user" {
  for_each = local.redshift_dbt_users

  cluster_identifier = module.datamart.cluster_identifier
  database           = "datamart"
  db_user            = "dpruser"
  statement_name     = "create-${each.key}-dbt-user-${local.environment}"
  sql                = "CALL create_user_if_missing('${each.value}');"

  depends_on = [aws_redshiftdata_statement.create_user_if_missing_procedure]
}

resource "aws_redshiftdata_statement" "grant_dbt_user_create" {
  for_each = local.redshift_dbt_users

  cluster_identifier = module.datamart.cluster_identifier
  database           = "datamart"
  db_user            = "dpruser"
  statement_name     = "grant-${each.key}-dbt-user-create-${local.environment}"
  sql                = "GRANT CREATE ON DATABASE datamart TO ${each.value};"

  depends_on = [aws_redshiftdata_statement.create_dbt_user]
}
