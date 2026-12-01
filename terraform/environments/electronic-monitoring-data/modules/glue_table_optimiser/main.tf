resource "aws_glue_catalog_table_optimizer" "standard_compaction" {
  for_each = {
    for key, item in local.tables_flattened :
    key => item
    if !contains(["test_results", "metrics"], item.db) && !contains(var.compaction_excluded_tables, key)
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

  depends_on = [null_resource.glue_tables_resolved]
}

resource "aws_glue_catalog_table_optimizer" "standard_retention" {
  for_each = {
    for key, item in local.tables_flattened :
    key => item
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

  depends_on = [null_resource.glue_tables_resolved]
}

resource "aws_glue_catalog_table_optimizer" "standard_orphan_file_deletion" {
  for_each = {
    for key, item in local.tables_flattened :
    key => item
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

  depends_on = [null_resource.glue_tables_resolved]
}
