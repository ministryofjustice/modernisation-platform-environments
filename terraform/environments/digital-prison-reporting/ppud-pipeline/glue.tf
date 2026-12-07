moved {
  from = module.dpr_glue_database[0].aws_glue_catalog_database.glue_database[0]
  to   = aws_glue_catalog_database.dpr[0]
}

# default glue db for dpr dbt profile in cadet 
# dbt needs a default schema without it schema changes will fail
resource "aws_glue_catalog_database" "dpr" {
  count = local.is-test ? 0 : 1

  name        = "dpr"
  description = "default database for dpr dbt profile in cadet - DO NOT DELETE"
  catalog_id  = data.aws_caller_identity.current.account_id

}
