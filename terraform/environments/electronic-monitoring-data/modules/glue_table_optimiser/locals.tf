locals {
  tables_to_optimize_flat = merge([
    for db_resource in list.aws_glue_catalog_table.tables : {
      for table in db_resource.results : "${db_resource.config.database_name}.${table.name}" => merge(
        var.table_optimizer_defaults,
        {
          database_name = db_resource.config.database_name
          table_name    = table.name
          table_location = try(table.storage_descriptor[0].location, null)
        }
      )
    }
  ]...)

  tables_to_compact_flat = {
    for table_key, table in local.tables_to_optimize_flat : table_key => table
    if !contains(var.compaction_excluded_tables, table_key)
  }
}
