data "aws_caller_identity" "current" {}

data "aws_region" "current" {}

list "aws_glue_catalog_table" "tables" {
  for_each = toset([for db in ["serco_fms", "allied_mdss"] : "${db}${local.db_suffix}"])
  
  config {
    database_name = each.value
  }
}
