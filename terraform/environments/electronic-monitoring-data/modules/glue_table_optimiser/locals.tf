locals {
  tables_flattened = {
    for item in flatten([
      for database_name in keys(data.external.glue_tables_by_database) : [
        for table_name in try(jsondecode(data.external.glue_tables_by_database[database_name].result.tables_json), []) : {
          db       = database_name
          table    = table_name
          location = lookup(try(jsondecode(data.external.glue_tables_by_database[database_name].result.locations_json), {}), table_name, null)
        }
      ]
    ]) : "${item.db}-${item.table}" => item
  }

  tables_filtered = {
    for key, item in local.tables_flattened :
    key => item
    if !contains(["test_results", "metrics"], item.db)
  }

  tables_for_compaction = {
    for key, item in local.tables_filtered :
    key => item
    if !contains(var.compaction_excluded_tables, key)
  }
}
