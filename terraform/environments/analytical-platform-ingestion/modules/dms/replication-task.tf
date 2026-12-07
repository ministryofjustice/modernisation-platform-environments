# Local to parse the JSON
locals {
  input_data = jsondecode(file(var.dms_mapping_rules))
  # Tables read through a filtered source view in this environment only (e.g. production)
  view_for_object = {
    for view in try(local.input_data.filtered_views, []) : view.object_name => view.view_name
    if contains(view.apply_to_environments, var.environment)
  }
  source_objects = [for object in local.input_data.objects : lookup(local.view_for_object, object, object)]
  objects        = [for object in local.source_objects : replace(object, "-", "_")]
  blobs          = local.input_data.blobs
  columns_to_exclude = [
    for column in local.input_data.columns_to_exclude :
    merge(column, { object_name = lookup(local.view_for_object, column.object_name, column.object_name) })
  ]
  rules = flatten(concat(
    [
      for idx, obj in local.objects : {
        rule-type   = "selection"
        rule-id     = idx + 1 # Using iteration number (1-based index)
        rule-name   = "include-${lower(obj)}"
        rule-action = "explicit"
        # table-type "all" ensures views (not just tables) are migrated, e.g. pol_vict_details
        object-locator = {
          schema-name = length(split(".", obj)) > 1 ? split(".", obj)[0] : local.input_data.schema
          table-name  = length(split(".", obj)) > 1 ? split(".", obj)[1] : obj
          table-type  = "all"
        }
      }
    ],
    [
      for idx, obj in local.objects : {
        rule-type   = "transformation"
        rule-id     = length(local.objects) + idx + 1
        rule-name   = "add-scn-${lower(obj)}"
        rule-action = "add-column"
        rule-target = "column"
        value       = "SCN"
        expression  = "$AR_H_STREAM_POSITION"
        data-type = {
          type   = "string"
          length = 50
        }
        object-locator = {
          schema-name = length(split(".", obj)) > 1 ? split(".", obj)[0] : local.input_data.schema
          table-name  = length(split(".", obj)) > 1 ? split(".", obj)[1] : obj
        }
      }
    ],
    [
      # Generate transformation rules for removing columns
      for idx, blob in local.blobs : {
        rule-type   = "transformation"
        rule-id     = (length(local.objects) * 2) + idx + 1
        rule-name   = "remove-${lower(blob.column_name)}-from-${lower(blob.object_name)}"
        rule-action = "remove-column"
        rule-target = "column"
        object-locator = {
          schema-name = length(split(".", blob.object_name)) > 1 ? split(".", blob.object_name)[0] : local.input_data.schema
          table-name  = length(split(".", blob.object_name)) > 1 ? split(".", blob.object_name)[1] : blob.object_name
          column-name = blob.column_name
        }
      }
    ],
    [
      # Generate transformation rules for removing columns
      for idx, column_to_exclude in local.columns_to_exclude : {
        rule-type   = "transformation"
        rule-id     = (length(local.objects) * 2) + length(local.blobs) + idx + 1
        rule-name   = "remove-${lower(column_to_exclude.column_name)}-from-${lower(column_to_exclude.object_name)}"
        rule-action = "remove-column"
        rule-target = "column"
        object-locator = {
          schema-name = length(split(".", column_to_exclude.object_name)) > 1 ? split(".", column_to_exclude.object_name)[0] : local.input_data.schema
          table-name  = length(split(".", column_to_exclude.object_name)) > 1 ? split(".", column_to_exclude.object_name)[1] : column_to_exclude.object_name
          column-name = column_to_exclude.column_name
        }
      }
    ],
    [
      for idx, obj in local.objects : {
        rule-type   = "transformation"
        rule-id     = (length(local.objects) * 3) + idx + 1
        rule-name   = "rename-${lower(obj)}"
        rule-action = "rename"
        rule-target = "table"
        value       = replace(obj, "_MV", "")
        object-locator = {
          schema-name = "MPTUSER"
          table-name  = obj
        }
      }
      if endswith(obj, "_MV")
    ],
    [
      # Filtered source views load under the original table name, e.g. dbo.VARIABLE_FILTERED -> VARIABLE
      for idx, obj in [for o in local.objects : o if endswith(upper(o), "_FILTERED")] : {
        rule-type   = "transformation"
        rule-id     = (length(local.objects) * 4) + length(local.blobs) + length(local.columns_to_exclude) + idx + 1
        rule-name   = "rename-${lower(obj)}"
        rule-action = "rename"
        rule-target = "table"
        value       = trimsuffix(upper(split(".", obj)[length(split(".", obj)) - 1]), "_FILTERED")
        object-locator = {
          schema-name = length(split(".", obj)) > 1 ? split(".", obj)[0] : local.input_data.schema
          table-name  = length(split(".", obj)) > 1 ? split(".", obj)[1] : obj
        }
      }
    ],
  ))
}


output "terraform_rules" {
  value = local.rules
}

resource "aws_dms_replication_task" "full_load_replication_task" {
  migration_type            = "full-load"
  replication_instance_arn  = aws_dms_replication_instance.instance.replication_instance_arn
  replication_task_id       = var.replication_task_id.full_load
  replication_task_settings = file("${path.module}/default_task_settings.json")
  source_endpoint_arn       = aws_dms_endpoint.source.endpoint_arn
  target_endpoint_arn       = aws_dms_s3_endpoint.s3_target.endpoint_arn
  table_mappings            = jsonencode({ rules : local.rules })
  start_replication_task    = false

  tags = merge(
    { Name = var.replication_task_id.full_load },
  var.tags)
}

resource "aws_dms_replication_task" "cdc_replication_task" {
  count                     = lookup(var.replication_task_id, "cdc", null) == null ? 0 : 1
  migration_type            = "cdc"
  cdc_start_time            = var.dms_source.cdc_start_time
  replication_instance_arn  = aws_dms_replication_instance.instance.replication_instance_arn
  replication_task_id       = var.replication_task_id.cdc
  replication_task_settings = file("${path.module}/default_task_settings.json")
  source_endpoint_arn       = aws_dms_endpoint.source.endpoint_arn
  target_endpoint_arn       = aws_dms_s3_endpoint.s3_target.endpoint_arn
  table_mappings            = jsonencode({ rules : local.rules })
  start_replication_task    = false

  tags = merge(
    { Name = var.replication_task_id.cdc },
    var.tags
  )
}
