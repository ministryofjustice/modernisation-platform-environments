locals {
  # Database created outside of data-lake.tf (currently only by the DMS module)
  external_databases = ["data-claims"]
}

resource "aws_lakeformation_permissions" "data_engineer_access_db" {
  for_each = toset(local.environments[local.environment].lakeformation_admins)
  permissions = [
    "DESCRIBE",
    "CREATE_TABLE",
  ]
  principal = each.value

  database {
    name = "raw"
  }
}

resource "aws_lakeformation_permissions" "data_engineer_access_table" {
  for_each = toset(local.environments[local.environment].lakeformation_admins)
  permissions = [
    "SELECT",
    "DESCRIBE",
    "ALTER",
    "DROP",
    "INSERT",
    "DELETE"
  ]
  principal = each.value

  table {
    database_name = "raw"
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "data_engineer_pda_raw_db" {
  for_each = toset(local.environments[local.environment].lakeformation_admins)
  permissions = [
    "DESCRIBE",
    "CREATE_TABLE",
  ]
  principal = each.value

  database {
    name = "pda-raw"
  }

  depends_on = [module.databases]
}

resource "aws_lakeformation_permissions" "data_engineer_pda_raw_table" {
  for_each = toset(local.environments[local.environment].lakeformation_admins)
  permissions = [
    "SELECT",
    "DESCRIBE",
    "ALTER",
    "DROP",
    "INSERT",
    "DELETE"
  ]
  principal = each.value

  table {
    database_name = "pda-raw"
    wildcard      = true
  }

  depends_on = [module.databases]
}

# Access for CaDeT role (Used by Airflow)
resource "aws_lakeformation_permissions" "airflow_dbs" {
  for_each = toset(concat(
    [for db in local.databases : db if db != "aws-athena-query-results"],
    local.external_databases
  ))
  permissions = ["CREATE_TABLE", "ALTER", "DROP", "DESCRIBE"]
  principal   = module.cadet_role.role_arn

  database {
    name = each.value
  }

  depends_on = [module.databases, module.cadet_role]
}

resource "aws_lakeformation_permissions" "airflow_tables" {
  for_each = toset(concat(
    [for db in local.databases : db if db != "aws-athena-query-results"],
    local.external_databases
  ))
  permissions = ["SELECT", "INSERT", "DELETE", "ALTER", "DROP", "DESCRIBE"]
  principal   = module.cadet_role.role_arn

  table {
    database_name = each.value
    wildcard      = true
  }

  depends_on = [module.databases, module.cadet_role]
}

resource "aws_lakeformation_permissions" "airflow_data_location" {
  for_each = module.data_lake_buckets

  permissions = ["DATA_LOCATION_ACCESS"]
  principal   = module.cadet_role.role_arn

  data_location {
    arn = each.value.bucket.arn
  }

  depends_on = [module.cadet_role]
}

# Remove after the double underscore db naming has been implemented.
# Delete laa database once new databases have been created for the models
resource "aws_lakeformation_permissions" "airflow_laa_db" {
  count       = local.is-test || local.is-preproduction ? 1 : 0
  permissions = ["CREATE_TABLE", "ALTER", "DROP", "DESCRIBE"]
  principal   = module.cadet_role.role_arn

  database {
    name = "laa"
  }

  depends_on = [module.cadet_role]
}

resource "aws_lakeformation_permissions" "airflow_laa_tables" {
  count       = local.is-test || local.is-preproduction ? 1 : 0
  permissions = ["SELECT", "INSERT", "DELETE", "ALTER", "DROP", "DESCRIBE"]
  principal   = module.cadet_role.role_arn

  table {
    database_name = "laa"
    wildcard      = true
  }

  depends_on = [module.databases, module.cadet_role]
}
