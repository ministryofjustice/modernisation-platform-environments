module "airflow_oidc" {
  source = "./modules/airflow-oidc"
}

module "cadet_role" {
  source = "./modules/cadet-role"

  identity_provider_arn = module.airflow_oidc.oidc_arn
  //extra_role_arns       = local.environments[local.environment].lakeformation_admins
  athena_workgroup_arn  = aws_athena_workgroup.laa.arn
  dbt_target_buckets = [
    for k, m in module.data_lake_buckets : m.bucket.id
    if k != "aws-athena-query-results"
  ]
  athena_results_bucket = module.data_lake_buckets["aws-athena-query-results"].bucket.id
  kms_key_arn           = aws_kms_key.data_lake_kms_key.arn
}
