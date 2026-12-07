#default glue db for dbt 
#dbt needs a default model without it schema changes will fail
module "dpr_glue_database" {
  count = local.is-test ? 0 : 1

  source = "../modules/glue_database"

  name           = "dpr"
  description    = "Glue Data Catalog - default database for dbt - DO NOT DELETE"
  aws_account_id = data.aws_caller_identity.current.account_id
  aws_region     = data.aws_region.current.region
}
