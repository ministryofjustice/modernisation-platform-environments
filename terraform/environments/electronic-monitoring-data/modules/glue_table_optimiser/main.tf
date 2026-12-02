resource "aws_glue_catalog_table_optimizer" "standard_compaction" {
  for_each      = var.tables_to_compact_flat
  catalog_id    = data.aws_caller_identity.current.account_id
  database_name = each.value.database_name
  table_name    = each.value.table_name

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
  for_each      = var.tables_to_optimize_flat
  catalog_id    = data.aws_caller_identity.current.account_id
  database_name = each.value.database_name
  table_name    = each.value.table_name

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
  for_each      = var.tables_to_optimize_flat
  catalog_id    = data.aws_caller_identity.current.account_id
  database_name = each.value.database_name
  table_name    = each.value.table_name

  configuration {
    role_arn = var.role_arn
    enabled  = true

    orphan_file_deletion_configuration {
      iceberg_configuration {
        orphan_file_retention_period_in_days = var.table_optimizer_defaults.orphan_file_retention_period_in_days
        run_rate_in_hours                    = var.table_optimizer_defaults.orphan_file_deletion_run_rate_in_hours
      }
    }
  }

  type = "orphan_file_deletion"

}
