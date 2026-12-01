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
}
