resource "aws_glue_catalog_table_optimizer" "standard_compaction" {
  for_each = {
    for item in flatten([
      for database_name in keys(data.external.glue_tables_by_database) : [
        for table_name in try(jsondecode(data.external.glue_tables_by_database[database_name].result.tables_json), []) : {
          db    = database_name
          table = table_name
        }
      ]
    ]) : "${item.db}-${item.table}" => item
    if !contains(["test_results", "metrics"], item.db) && !contains(var.compaction_excluded_tables, "${item.db}-${item.table}")
  }

  catalog_id    = data.aws_caller_identity.current.account_id
  database_name = each.value.db
  table_name    = each.value.table

  configuration {
    role_arn = var.role_arn
    enabled  = true

    compaction_configuration {
      iceberg_configuration {
        strategy              = "binpack"
        min_input_files       = var.table_optimizer_defaults.min_input_files
        delete_file_threshold = var.table_optimizer_defaults.delete_file_threshold
      }
    }
  }

  type = "compaction"
}

resource "aws_glue_catalog_table_optimizer" "standard_retention" {
  for_each = {
    for item in flatten([
      for database_name in keys(data.external.glue_tables_by_database) : [
        for table_name in try(jsondecode(data.external.glue_tables_by_database[database_name].result.tables_json), []) : {
          db       = database_name
          table    = table_name
          location = lookup(try(jsondecode(data.external.glue_tables_by_database[database_name].result.locations_json), {}), table_name, null)
        }
      ]
    ]) : "${item.db}-${item.table}" => item
    if !contains(["test_results", "metrics"], item.db)
  }

  catalog_id    = data.aws_caller_identity.current.account_id
  database_name = each.value.db
  table_name    = each.value.table

  configuration {
    role_arn = var.role_arn
    enabled  = true

    retention_configuration {
      iceberg_configuration {
        snapshot_retention_period_in_days = var.table_optimizer_defaults.snapshot_retention_period_in_days
        number_of_snapshots_to_retain     = var.table_optimizer_defaults.number_of_snapshots_to_retain
        clean_expired_files               = true
        run_rate_in_hours                 = var.table_optimizer_defaults.retention_run_rate_in_hours
      }
    }
  }

  type = "retention"
}

resource "aws_glue_catalog_table_optimizer" "standard_orphan_file_deletion" {
  for_each = {
    for item in flatten([
      for database_name in keys(data.external.glue_tables_by_database) : [
        for table_name in try(jsondecode(data.external.glue_tables_by_database[database_name].result.tables_json), []) : {
          db       = database_name
          table    = table_name
          location = lookup(try(jsondecode(data.external.glue_tables_by_database[database_name].result.locations_json), {}), table_name, null)
        }
      ]
    ]) : "${item.db}-${item.table}" => item
    if !contains(["test_results", "metrics"], item.db)
  }

  catalog_id    = data.aws_caller_identity.current.account_id
  database_name = each.value.db
  table_name    = each.value.table

  configuration {
    role_arn = var.role_arn
    enabled  = true

    orphan_file_deletion_configuration {
      iceberg_configuration {
        orphan_file_retention_period_in_days = var.table_optimizer_defaults.orphan_file_retention_period_in_days
        run_rate_in_hours                    = var.table_optimizer_defaults.orphan_file_deletion_run_rate_in_hours
        location                             = each.value.location
      }
    }
  }

  type = "orphan_file_deletion"
}
