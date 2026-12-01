locals {
  tables = {
    for database_name in keys(data.external.glue_tables_by_database) : database_name => {
      for table_name in try(jsondecode(data.external.glue_tables_by_database[database_name].result.tables_json), []) : table_name => {
        db       = database_name
        table    = table_name
        location = lookup(try(jsondecode(data.external.glue_tables_by_database[database_name].result.locations_json), {}), table_name, null)
      }
    }
  }

  tables_flattened = merge([
    for db, tables_map in local.tables : {
      for table_name, table_value in tables_map : "${db}-${table_name}" => table_value
    }
  ]...)
}
