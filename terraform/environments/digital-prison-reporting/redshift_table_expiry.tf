locals {
  split_lambda_redshift_table_expiry_jar_version = "v0.0.25"
  split_lambda_redshift_table_expiry_code_s3_key = (
    local.env == "production" || local.env == "preproduction"
    ? "build-artifacts/digital-prison-reporting-lambdas/jars/digital-prison-reporting-lambdas-${local.split_lambda_redshift_table_expiry_jar_version}.rel-all.jar"
    : "build-artifacts/digital-prison-reporting-lambdas/jars/digital-prison-reporting-lambdas-${local.split_lambda_redshift_table_expiry_jar_version}-all.jar"
  )
}

module "redshift_table_expiry_lambda" {
  source = "./modules/lambdas/generic"

  enable_lambda  = local.lambda_redshift_table_expiry_enabled
  name           = local.lambda_redshift_table_expiry_name
  s3_bucket      = local.lambda_redshift_table_expiry_code_s3_bucket
  s3_key         = local.lambda_redshift_table_expiry_code_s3_key
  handler        = local.lambda_redshift_table_expiry_handler
  runtime        = local.lambda_redshift_table_expiry_runtime
  policies       = local.lambda_redshift_table_expiry_policies
  tracing        = local.lambda_redshift_table_expiry_tracing
  timeout        = local.lambda_redshift_table_expiry_timeout_seconds
  memory_size    = local.lambda_redshift_table_expiry_memory_size
  lambda_trigger = false

  log_retention_in_days = local.lambda_log_retention_in_days

  env_vars = {
    "CLUSTER_ID"            = local.lambda_redshift_table_expiry_cluster_id
    "DB_NAME"               = local.lambda_redshift_table_expiry_database_name
    "CREDENTIAL_SECRET_ARN" = local.lambda_redshift_table_expiry_secret_arn
    "EXPIRY_SECONDS"        = local.lambda_redshift_table_expiry_seconds
  }

  vpc_settings = {
    subnet_ids         = [data.aws_subnet.data_subnets_a.id, data.aws_subnet.data_subnets_b.id, data.aws_subnet.data_subnets_c.id]
    security_group_ids = [aws_security_group.lambda_generic[0].id]
  }

  tags = merge(
    local.all_tags,
    {
      dpr-name           = local.lambda_redshift_table_expiry_name
      dpr-jira           = "DPR2-991"
      dpr-resource-group = "Front-End"
      dpr-resource-type  = "lambda"
    }
  )

}

module "redshift_table_expiry_lambda_split" {
  for_each = local.reporting_apps
  source   = "./modules/lambdas/generic"

  enable_lambda = local.lambda_redshift_table_expiry_enabled
  name          = "${local.lambda_redshift_table_expiry_name}-${each.key}"
  s3_bucket     = local.lambda_redshift_table_expiry_code_s3_bucket
  s3_key        = local.split_lambda_redshift_table_expiry_code_s3_key
  handler       = local.lambda_redshift_table_expiry_handler
  runtime       = local.lambda_redshift_table_expiry_runtime
  policies = [
    "arn:aws:iam::${local.account_id}:policy/${local.s3_read_access_policy}",
    "arn:aws:iam::${local.account_id}:policy/${local.kms_read_access_policy}",
    "arn:aws:iam::${local.account_id}:policy/${local.project}-reporting-${each.key}-access",
    "arn:aws:iam::${local.account_id}:policy/${each.key}-redshift-secret-access-policy",
    "arn:aws:iam::${local.account_id}:policy/${local.lambda_redshift_table_expiry_name}-redshift-dataapi-access",
  ]
  tracing        = local.lambda_redshift_table_expiry_tracing
  timeout        = local.lambda_redshift_table_expiry_timeout_seconds
  memory_size    = local.lambda_redshift_table_expiry_memory_size
  lambda_trigger = false

  log_retention_in_days = local.lambda_log_retention_in_days

  env_vars = {
    "CLUSTER_ID"            = local.lambda_redshift_table_expiry_cluster_id
    "DB_NAME"               = local.lambda_redshift_table_expiry_database_name
    "DB_SCHEMA"             = each.value.results_database
    "CREDENTIAL_SECRET_ARN" = aws_secretsmanager_secret.redshift_app_user[each.key].arn
    "EXPIRY_SECONDS"        = local.lambda_redshift_table_expiry_seconds
  }

  vpc_settings = {
    subnet_ids         = [data.aws_subnet.data_subnets_a.id, data.aws_subnet.data_subnets_b.id, data.aws_subnet.data_subnets_c.id]
    security_group_ids = [aws_security_group.lambda_generic[0].id]
  }

  tags = merge(
    local.all_tags,
    {
      dpr-name           = local.lambda_redshift_table_expiry_name
      dpr-jira           = "DPR2-991"
      dpr-resource-group = "Front-End"
      dpr-resource-type  = "lambda"
    }
  )

  depends_on = [
    aws_iam_policy.redshift_secret,
    aws_iam_policy.reporting_prisons_access,
    aws_iam_policy.reporting_probation_access
  ]
}

resource "aws_iam_policy" "redshift_expiry_lambda_dataapi_access" {
  name        = "${local.lambda_redshift_table_expiry_name}-redshift-dataapi-access"
  description = "Specific redshift dataapi access needed for redshift expiry lambda"
  policy      = data.aws_iam_policy_document.redshift_expiry_lambda_dataapi_access.json
}

data "aws_iam_policy_document" "redshift_expiry_lambda_dataapi_access" {
  statement {
    actions = [
      "redshift-data:ExecuteStatement",
    ]
    resources = [
      "arn:aws:redshift:${local.account_region}:${local.account_id}:cluster:${local.redshift_cluster_name}"
    ]
  }

  statement {
    actions = [
      "redshift-data:GetStatementResult",
      "redshift-data:DescribeStatement",
    ]
    resources = [
      "*"
    ]
  }
}

module "step_function_notification_lambda_trigger" {
  source = "./modules/lambda_trigger"

  enable_lambda_trigger = local.lambda_redshift_table_expiry_enabled

  event_name           = local.lambda_redshift_table_expiry_name
  lambda_function_arn  = module.redshift_table_expiry_lambda.lambda_function
  lambda_function_name = module.redshift_table_expiry_lambda.lambda_name

  trigger_schedule_expression = local.lambda_redshift_table_expiry_schedule_expression
}

module "step_function_notification_lambda_trigger_split" {
  for_each = module.redshift_table_expiry_lambda_split
  source   = "./modules/lambda_trigger"

  enable_lambda_trigger = local.lambda_redshift_table_expiry_enabled

  event_name           = "${local.lambda_redshift_table_expiry_name}-${each.key}"
  lambda_function_arn  = each.value.lambda_function
  lambda_function_name = each.value.lambda_name

  trigger_schedule_expression = local.lambda_redshift_table_expiry_schedule_expression
}
