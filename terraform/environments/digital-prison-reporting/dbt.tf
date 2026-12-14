# dbt Redshift users for hmpps-datahub-data-products.
#
# Enable per environment with application_variables.json:
#   "enable_dbt_users": true,
#   "dbt_users": {
#     "generic": {
#       "username": "datahub_dbt_generic",
#       "grant_create_on_database": true,
#       "source_schemas": ["prisons", "probation"]
#     }
#   }
#
# Each map entry creates:
#   - a passwordless Redshift user + secret + grants
#   - its own GitHub OIDC role (dpr-dbt-<key>-github-deploy-role)
#     with GetClusterCredentials scoped to that username only
#
# To add a domain-scoped user later, add another map entry, e.g.:
#   "sentence_plan": {
#     "username": "dbt_sentence_plan",
#     "grant_create_on_database": true,
#     "source_schemas": ["probation"]
#   }
# Then point that workflow at AWS_ROLE_NAME: dpr-dbt-sentence_plan-github-deploy-role
# and DBT_REDSHIFT_USER: dbt_sentence_plan.

module "dbt_redshift_user" {
  for_each = local.enable_dbt_users ? local.dbt_users : {}

  source = "./modules/dbt_redshift_user"

  project_id               = local.project
  env                      = local.environment
  user_key                 = each.key
  username                 = each.value.username
  grant_create_on_database = try(each.value.grant_create_on_database, true)
  source_schemas           = try(each.value.source_schemas, [])
  database_name            = module.datamart.cluster_database_name
  cluster_identifier       = module.datamart.cluster_identifier
  cluster_endpoint         = module.datamart.cluster_endpoint
  cluster_port             = module.datamart.cluster_port
  cluster_arn              = module.datamart.cluster_arn
  account_id               = local.account_id
  account_region           = local.account_region
  kms_key_arn              = aws_kms_key.redshift-kms-key.arn
  jira                     = "DHS-996"
  tags                     = local.all_tags

  depends_on = [aws_redshiftdata_statement.create_user_if_missing_procedure]
}
