locals {
  pda_table_names = toset(["access_points", "procurement_areas", "provider_offices"])
  pda_mapping_paths = {
    for filename in fileset("${path.module}/table_mappings", "*.json") :
    trimsuffix(filename, ".json") => "${path.module}/table_mappings/${filename}"
    if contains(local.pda_table_names, trimsuffix(filename, ".json"))
  }

  pda_iceberg_types = {
    string    = "string"
    bigint    = "long"
    double    = "double"
    boolean   = "boolean"
    date      = "date"
    timestamp = "timestamp"
  }

  pda_lineage_required = {
    _row_id          = true
    _source_endpoint = true
    _mojap_timestamp = false
    _image_version   = false
  }
}

resource "aws_glue_catalog_table" "pda-iceberg" {
  for_each = {
    for name in local.pda_table_names : name => jsondecode(file(local.pda_mapping_paths[name]))
    if local.airflow_pda_enabled
  }

  catalog_id    = local.current_account_id
  database_name = local.airflow_pda_target_database
  name          = each.key

  open_table_format_input {
    iceberg_input {
      metadata_operation = "CREATE"
      version            = each.value.iceberg_version

      iceberg_table_input {
        location = "s3://${module.data_lake_buckets[local.airflow_pda_target_database].bucket.id}/${local.airflow_pda_target_database}/${each.key}/"

        schema {
          schema_id = 0
          type      = "struct"

          dynamic "fields" {
            for_each = each.value.columns

            content {
              id       = fields.value.id
              name     = fields.value.name
              required = fields.value.required
              type     = jsonencode(local.pda_iceberg_types[fields.value.athena_type])
              doc      = try(fields.value.description, null)
            }
          }
        }
      }
    }
  }

  lifecycle {
    prevent_destroy = true

    precondition {
      condition     = each.key == each.value.table_name
      error_message = "The PDA mapping filename must match its table_name."
    }

    precondition {
      condition     = each.value.iceberg_version == 2 && length(each.value.columns) > 0
      error_message = "A PDA table mapping must declare Iceberg version 2 and at least one column."
    }

    precondition {
      condition = (
        length(distinct([for column in each.value.columns : column.id])) == length(each.value.columns) &&
        alltrue([for column in each.value.columns : column.id > 0 && floor(column.id) == column.id])
      )
      error_message = "Iceberg column IDs must be unique positive integers."
    }

    precondition {
      condition     = length(distinct([for column in each.value.columns : column.name])) == length(each.value.columns)
      error_message = "Iceberg column names must be unique within each PDA table."
    }

    precondition {
      condition     = alltrue([for column in each.value.columns : contains(keys(local.pda_iceberg_types), column.athena_type)])
      error_message = "A PDA table column declares an unsupported Athena type."
    }

    precondition {
      condition = length(setsubtract(
        toset(each.value.required_business_columns),
        toset([for column in each.value.columns : column.name])
      )) == 0
      error_message = "The PDA mapping is missing a required business column."
    }

    precondition {
      condition = alltrue([
        for name, required in local.pda_lineage_required :
        contains([for column in each.value.columns : column.name if column.required == required], name)
      ])
      error_message = "The PDA mapping must include all four lineage columns with their expected required flags."
    }
  }

  # The database module also registers the parent S3 prefix with Lake Formation.
  depends_on = [module.databases]
}
