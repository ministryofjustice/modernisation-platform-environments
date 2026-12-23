# Redshift users for various lambdas. Each user's credentials are in its own secret. Their grants
# are made by the Redshift migrations in digital-prison-reporting-transfer-component.

locals {
  redshift_lambda_users = {
    multiphase_lambda = "multiphase_lambda"
  }
}

resource "random_password" "redshift_lambda_user" {
  for_each = local.redshift_lambda_users

  length      = 32
  min_lower   = 1
  min_numeric = 1
  min_upper   = 1
  special     = false
}

resource "aws_secretsmanager_secret" "redshift_lambda_user" {
  #checkov:skip=CKV2_AWS_57: "Ignore - Manual rotation for application user"
  #checkov:skip=CKV_AWS_149: "Using KMS encryption via kms_key_id"
  for_each = local.redshift_lambda_users

  description = "Redshift connect details for ${each.value}"
  name        = "${local.project}-redshift-${each.key}-secret-${local.environment}"
  kms_key_id  = aws_kms_key.redshift-kms-key.arn

  tags = merge(
    local.all_tags,
    {
      dpr-name          = "${local.project}-redshift-${each.key}-secret-${local.environment}"
      dpr-resource-type = "Secret"
      dpr-jira          = "DHS-909"
    }
  )
}

resource "aws_secretsmanager_secret_version" "redshift_lambda_user" {
  for_each = local.redshift_lambda_users

  secret_id = aws_secretsmanager_secret.redshift_lambda_user[each.key].id
  secret_string = jsonencode({
    username            = each.value
    password            = random_password.redshift_lambda_user[each.key].result
    engine              = "redshift"
    host                = module.datamart.cluster_endpoint
    port                = tostring(module.datamart.cluster_port)
    dbClusterIdentifier = module.datamart.cluster_identifier
    database            = module.datamart.cluster_database_name
  })
}

resource "aws_redshiftdata_statement" "create_lambda_user" {
  for_each = local.redshift_lambda_users

  cluster_identifier = module.datamart.cluster_identifier
  database           = "datamart"
  db_user            = "dpruser"
  statement_name     = "create-${each.key}-app-user-${local.environment}"
  sql                = "CALL create_user_if_missing('${each.value}');"

  depends_on = [aws_redshiftdata_statement.create_user_if_missing_procedure]
}

resource "aws_redshiftdata_statement" "set_lambda_user_password" {
  for_each = local.redshift_lambda_users

  cluster_identifier = module.datamart.cluster_identifier
  database           = "datamart"
  db_user            = "dpruser"
  statement_name     = "set-${each.key}-app-user-password-${local.environment}"
  # Redshift's MD5 form is 'md5' followed by the MD5 of the password and the user name concatenated
  sql = "ALTER USER ${each.value} PASSWORD 'md5${md5("${random_password.redshift_lambda_user[each.key].result}${each.value}")}';"

  depends_on = [aws_redshiftdata_statement.create_lambda_user]
}
