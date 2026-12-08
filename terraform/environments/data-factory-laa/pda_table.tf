locals {
  pda_mapping_dir = "${path.module}/table_mappings/pda"
  pda_mappings = {
    for filename in fileset(local.pda_mapping_dir, "*.json") :
    trimsuffix(filename, ".json") => jsondecode(file("${local.pda_mapping_dir}/${filename}"))
    if local.airflow_pda_enabled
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
  for_each = local.pda_mappings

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
    prevent_destroy = false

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
      condition = (
        [for column in each.value.columns : column.name if startswith(column.name, "_")] ==
        ["_row_id", "_source_endpoint", "_mojap_timestamp", "_image_version"] &&
        alltrue([for column in each.value.columns : column.required == local.pda_lineage_required[column.name] if contains(keys(local.pda_lineage_required), column.name)])
      )
      error_message = "Only the four approved PDA lineage columns are permitted, in contract order with their expected required flags."
    }
  }

  # A bucket ID alone does not order CreateTable after the bucket policy update.
  depends_on = [module.data_lake_buckets, module.databases]
}
