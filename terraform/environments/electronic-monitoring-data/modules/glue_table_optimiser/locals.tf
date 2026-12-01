locals {
  tables_to_optimize_flat = length(keys(data.external.glue_tables_by_database)) == 0 ? {} : merge([
    for database_name in keys(data.external.glue_tables_by_database) : {
      for table_name, table_value in try(
        {
          for tn in try(jsondecode(data.external.glue_tables_by_database[database_name].result.tables_json), []) : tn => merge(
            var.table_optimizer_defaults,
            {
              database_name  = database_name
              table_name     = tn
              table_location = lookup(try(jsondecode(data.external.glue_tables_by_database[database_name].result.locations_json), {}), tn, null)
            }
          )
        },
        {}
      ) : "${database_name}-${table_name}" => table_value
      if !contains(["test_results", "metrics"], database_name)
    }
  ]...)

  tables_to_compact_flat = {
    for table_key, table in local.tables_to_optimize_flat : table_key => table
    if !contains(var.compaction_excluded_tables, table_key)
  }
}


