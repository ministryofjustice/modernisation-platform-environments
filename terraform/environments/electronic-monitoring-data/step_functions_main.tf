# ------------------------------------------
# Unzip Files
# ------------------------------------------

module "get_zipped_file_api" {
  source       = "./modules/step_function"
  name         = "get_zipped_file_api"
  iam_policies = tomap({ "trigger_unzip_lambda" = aws_iam_policy.trigger_unzip_lambda })
  variable_dictionary = tomap(
    {
      "unzip_file_name"            = module.unzip_single_file.lambda_function_name,
      "pre_signed_url_lambda_name" = module.unzipped_presigned_url.lambda_function_name
    }
  )
  type = "EXPRESS"
}


# ------------------------------------------
# DLT Iceberg Maintenance Step Function
# ------------------------------------------

module "dlt_iceberg_maintenance" {
  source       = "./modules/step_function"
  name         = "dlt-iceberg-maintenance"
  type         = "STANDARD"
  iam_policies = tomap({ "invoke_maintenance_lambdas" = aws_iam_policy.dlt_iceberg_maintenance_invoke })
  variable_dictionary = tomap({
    "trigger_arn" = module.trigger_dlt_iceberg_maintenance.lambda_function_arn,
    "poll_arn"    = module.poll_dlt_iceberg_maintenance.lambda_function_arn,
  })
}


# ------------------------------------------
# Data Cut Back Step Function
# ------------------------------------------

module "data_cutback_step_function" {
  count = local.is-development || local.is-production ? 1 : 0

  source       = "./modules/step_function"
  name         = "data_cutback"
  iam_policies = tomap({ "data_cutback_step_function_policy" = aws_iam_policy.data_cutback_step_function_policy[0] })
  variable_dictionary = tomap(
    {
      "data_cutback" = module.data_cutback[0].lambda_function_name,
    }
  )
  type = "STANDARD"
}


# ------------------------------------------
# Ears and Sars Step funtion
# ------------------------------------------

module "ears_sars_step_function" {
  count = local.is-development || local.is-preproduction || local.is-production ? 1 : 0

  source       = "./modules/step_function"
  name         = "ears_sars"
  iam_policies = tomap({ "ears_sars_step_function_policy" = aws_iam_policy.ears_sars_step_function_policy[0] })
  variable_dictionary = tomap(
    {
      "ears_sars_request"   = module.ears_sars_request[0].lambda_function_name,
      "write_to_sharepoint" = module.write_to_sharepoint[0].lambda_function_name,
      "send_email"          = module.send_ear_sar_response[0].lambda_function_name,
    }
  )
  type = "STANDARD"
}


# ------------------------------------------
# GDPR Step Function
# ------------------------------------------

module "gdpr_deletion_step_function" {
  count        = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  source       = "./modules/step_function"
  name         = "gdpr_deletion"
  iam_policies = tomap({ "gdpr_deletion_step_function_policy" = aws_iam_policy.gdpr_delete_iam_policy[0] })
  variable_dictionary = tomap(
    {
      "cluster_arn"              = aws_ecs_cluster.emds-gdpr-cluster[0].arn
      "task_definition_family"   = aws_ecs_task_definition.emds-gdpr-structured-data-deletion[0].family
      "container_name"           = "emds_gdpr_structured_data_deletion_job"
      "security_groups_json"     = jsonencode([aws_security_group.ecs_generic.id])
      "subnets_json"             = jsonencode(data.aws_subnets.shared-private.ids)
      "athena_output_bucket"     = "s3://${module.s3-athena-bucket.bucket.id}/output/"
      "control_lambda_arn"       = module.gdpr_unstructured_control_lambda[0].lambda_function_arn
      "batch_job_queue_arn"      = aws_batch_job_queue.shred_unstructured_from_zip_batch_queue[0].arn
      "batch_job_definition_arn" = aws_batch_job_definition.shred_unstructured_from_zip_job.arn
      "sns_topic_arn"            = aws_sns_topic.emds_alerts.arn
      "environment_name"         = local.environment_shorthand
    }
  )
  type = "STANDARD"
}


# ------------------------------------------
# Iceberg Step Function
# ------------------------------------------


module "iceberg_table_maintenance_step_function" {
  count        = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  source       = "./modules/step_function"
  name         = "iceberg_table_maintenance"
  iam_policies = tomap({ "gdpr_deletion_step_function_policy" = aws_iam_policy.gdpr_delete_iam_policy[0] })
  variable_dictionary = tomap(
    {
      "cluster_arn"            = aws_ecs_cluster.emds-gdpr-cluster[0].arn
      "task_definition_family" = aws_ecs_task_definition.emds-gdpr-iceberg-table-maintenance[0].family
      "container_name"         = "emds_gdpr_iceberg_table_maintenance_job"
      "security_groups_json"   = jsonencode([aws_security_group.ecs_generic.id])
      "subnets_json"           = jsonencode(data.aws_subnets.shared-private.ids)
      "athena_output_bucket"   = "s3://${module.s3-athena-bucket.bucket.id}/output/"
    }
  )
  type = "STANDARD"
}

# ------------------------------------------
# Merge into staged position step function
# ------------------------------------------

module "merge_into_mdss_staged_position" {
  source                  = "./modules/merge_into_reconciler"
  function_to_iterate     = module.merge_mdss_staged_position[0]
  planner_function_arn    = module.merge_redrive_planner.lambda_function_arn
  reconciliation_consumer = "STAGED"
}

# ------------------------------------------
# Merge into staged event step function
# ------------------------------------------

module "merge_into_mdss_staged_event" {
  source              = "./modules/merge_into_reconciler"
  function_to_iterate = module.merge_mdss_staged_event[0]
}

# ------------------------------------------
# Merge into emdi position step function
# ------------------------------------------

module "merge_into_emdi_position" {
  source                          = "./modules/merge_into_reconciler"
  function_to_iterate             = module.merge_emdi_position[0]
  planner_function_arn            = module.merge_redrive_planner.lambda_function_arn
  reconciliation_consumer         = "EMDI"
  reconciliation_state_prefix_arn = "${module.s3-logging-bucket.bucket.arn}/downstream-reconciliation/${local.environment_shorthand}"

  merge_queue = {
    arn              = aws_sqs_queue.merge_emdi_position.arn
    url              = aws_sqs_queue.merge_emdi_position.id
    message_group_id = "EMDI_POSITION"
  }
}

# ------------------------------------------
# Merge into ac position step function
# ------------------------------------------

module "merge_into_mdss_ac_position" {
  source                          = "./modules/merge_into_reconciler"
  function_to_iterate             = module.merge_ac_position[0]
  planner_function_arn            = module.merge_redrive_planner.lambda_function_arn
  reconciliation_consumer         = "AC"
  reconciliation_state_prefix_arn = "${module.s3-logging-bucket.bucket.arn}/downstream-reconciliation/${local.environment_shorthand}"
}

# ------------------------------------------
# Downstream reconciliation audit
# ------------------------------------------

module "downstream_reconciliation_audit" {
  source = "./modules/step_function"
  name   = "downstream-reconciliation-audit"
  type   = "STANDARD"
  iam_policies = tomap({
    downstream_reconciliation_audit = (
      aws_iam_policy.downstream_reconciliation_audit
    )
  })

  variable_dictionary = tomap({
    planner_function_name = module.merge_redrive_planner.lambda_function_name
  })
}

# ------------------------------------------------------------------------------
# Staging DB janitor Step Function
# ------------------------------------------------------------------------------

resource "aws_sfn_state_machine" "staging_db_janitor" {
  name     = "staging_db_janitor"
  role_arn = aws_iam_role.staging_db_janitor_state_machine.arn

  definition = jsonencode(
    {
      Comment = "Orchestrates stale staging database cleanup in batches."
      StartAt = "JanitorBatch"
      States = {
        JanitorBatch = {
          Type     = "Task"
          Resource = "arn:aws:states:::lambda:invoke"
          Parameters = {
            FunctionName = module.staging_db_janitor.lambda_function_arn
            Payload = {
              "thread_id.$"             = "$.thread_id"
              "alarm_name.$"            = "$.alarm_name"
              "batch_number.$"          = "$.batch_number"
              "stale_minutes.$"         = "$.stale_minutes"
              "max_databases_per_run.$" = "$.max_databases_per_run"
            }
          }
          OutputPath = "$.Payload"
          Retry = [
            {
              ErrorEquals = [
                "Lambda.ServiceException",
                "Lambda.AWSLambdaException",
                "Lambda.SdkClientException",
                "Lambda.TooManyRequestsException"
              ]
              IntervalSeconds = 2
              BackoffRate     = 2
              MaxAttempts     = 3
            }
          ]
          Next = "CheckStatus"
        }

        CheckStatus = {
          Type = "Choice"
          Choices = [
            {
              Variable     = "$.status"
              StringEquals = "continuing"
              Next         = "WaitBeforeNextBatch"
            },
            {
              Variable     = "$.status"
              StringEquals = "ok"
              Next         = "Complete"
            },
            {
              Variable     = "$.status"
              StringEquals = "halted"
              Next         = "Halted"
            }
          ]
          Default = "UnexpectedResult"
        }

        WaitBeforeNextBatch = {
          Type    = "Wait"
          Seconds = 15
          Next    = "PrepareNextBatch"
        }

        PrepareNextBatch = {
          Type = "Pass"
          Parameters = {
            "thread_id.$"             = "$.thread_id"
            "alarm_name.$"            = "$.alarm_name"
            "batch_number.$"          = "$.next_batch_number"
            "stale_minutes.$"         = "$.stale_minutes"
            "max_databases_per_run.$" = "$.max_databases_per_run"
          }
          Next = "JanitorBatch"
        }

        Complete = {
          Type = "Succeed"
        }

        Halted = {
          Type  = "Fail"
          Error = "StagingDbCleanupHalted"
          Cause = "The janitor made no progress and stopped safely."
        }

        UnexpectedResult = {
          Type  = "Fail"
          Error = "UnexpectedJanitorResult"
          Cause = "The janitor returned an unexpected status."
        }
      }
    }
  )
}

# ------------------------------------------------------------------------------
# Landing DLQ redriver Step Function
# ------------------------------------------------------------------------------

locals {
  landing_dlq_redrive_settle_seconds = 300
}

resource "aws_sfn_state_machine" "landing_dlq_redriver" {
  name     = "landing_dlq_redriver"
  role_arn = aws_iam_role.landing_dlq_redriver_state_machine.arn

  definition = jsonencode({
    Comment = "Redrives landing DLQ messages after CloudWatch DLQ alarms."
    StartAt = "RedriverBatch"
    States = {
      RedriverBatch = {
        Type     = "Task"
        Resource = "arn:aws:states:::lambda:invoke"
        Parameters = {
          FunctionName = module.landing_file_dlq_redriver.lambda_function_arn
          "Payload.$"  = "$"
        }
        OutputPath = "$.Payload"
        Retry = [
          {
            ErrorEquals = [
              "Lambda.ServiceException",
              "Lambda.AWSLambdaException",
              "Lambda.SdkClientException",
              "Lambda.TooManyRequestsException",
            ]
            IntervalSeconds = 2
            BackoffRate     = 2
            MaxAttempts     = 3
          }
        ]
        Next = "CheckStatus"
      }

      CheckStatus = {
        Type = "Choice"
        Choices = [
          {
            Variable     = "$.status"
            StringEquals = "continuing"
            Next         = "WaitBeforeNextBatch"
          },
          {
            Variable     = "$.status"
            StringEquals = "settling"
            Next         = "WaitAfterReplay"
          },
          {
            Variable     = "$.status"
            StringEquals = "ok"
            Next         = "Complete"
          },
          {
            Variable     = "$.status"
            StringEquals = "completed_with_manual_items"
            Next         = "Complete"
          },
          {
            Variable     = "$.status"
            StringEquals = "completed_with_retry_limit_items"
            Next         = "Complete"
          },
          {
            Variable = "$.status"
            StringEquals = join("", [
              "completed_with_manual_and_retry_",
              "limit_items",
            ])
            Next = "Complete"
          },
          {
            Variable     = "$.status"
            StringEquals = "completed_with_invalid_items"
            Next         = "Complete"
          },
          {
            Variable     = "$.status"
            StringEquals = "halted_at_batch_limit"
            Next         = "Complete"
          },
          {
            Variable     = "$.status"
            StringEquals = "halted"
            Next         = "Complete"
          },
          {
            Variable     = "$.status"
            StringEquals = "ignored"
            Next         = "Complete"
          }
        ]
        Default = "UnexpectedResult"
      }

      WaitBeforeNextBatch = {
        Type    = "Wait"
        Seconds = 30
        Next    = "RedriverBatch"
      }

      WaitAfterReplay = {
        Type    = "Wait"
        Seconds = local.landing_dlq_redrive_settle_seconds
        Next    = "RedriverBatch"
      }

      Complete = {
        Type = "Succeed"
      }

      UnexpectedResult = {
        Type  = "Fail"
        Error = "UnexpectedLandingRedriverResult"
        Cause = "The landing redriver returned an unexpected status."
      }
    }
  })
}

# --------------------------------------------
# Trigger create-a-derived-table step function
# --------------------------------------------

locals {
  cpr_lf_grants = [{
      database      = "intermediate_fms${local.dbt_suffix}"
      principal_arn = module.emd_api_integration_role.iam_role_arn
      tables = [
        "int_device_wearer_incr",
      ]
      table_permissions = [
        "SELECT",
        "DESCRIBE",
      ]
    }]
  post_cadt_lf_grants = [
    {
      database             = "acquisitive_crime${local.dbt_suffix}"
      principal_arn        = aws_iam_role.merge_redrive_planner.arn
      database_permissions = ["DESCRIBE"]
      tables = [
        "position",
        "device_activations",
      ]
      table_permissions = [
        "SELECT",
        "DESCRIBE",
      ]
    },
    {
      database             = "data_insights${local.dbt_suffix}"
      principal_arn        = aws_iam_role.merge_redrive_planner.arn
      database_permissions = ["DESCRIBE"]
      tables = [
        "position",
        "device_activations",
      ]
      table_permissions = [
        "SELECT",
        "DESCRIBE",
      ]
    },
    {
      database      = "derived${local.dbt_suffix}"
      principal_arn = module.send_data_quality_tables_to_serco_iam_role.arn
      tables = [
        "data_quality_device_wearer",
      ]
      table_permissions = [
        "SELECT",
        "DESCRIBE",
      ]
    }
  ]
}



module "trigger_cadt_step_function" {
  source       = "./modules/step_function"
  name         = "trigger-create-a-derived-table"
  iam_policies = tomap({ "trigger_cadt_step_function_policy" = aws_iam_policy.trigger_cadt_step_function_policy })
  variable_dictionary = tomap(
    {
      "trigger_cadt" = module.trigger_cadt.lambda_function_name,
      "trigger_cpr"  = module.trigger_api_integration[0].lambda_function_name,
      "environment"  = local.environment,
      "poll_cadt"    = module.poll_cadt.lambda_function_name,
      "grant_lf_permissions" = (
        module.lake_formation_permission_granter.lambda_function_name
      ),
      "cpr_lf_permission_grants" = jsonencode({
        fail_on_missing = true
        grants          = local.cpr_lf_grants
      }),
      "dq_lambda_function" = module.send_data_quality_tables_to_serco.lambda_function_name,
      "dbt_suffix"         = local.dbt_suffix,
      "lf_permission_grants" = jsonencode({
        fail_on_missing = true
        grants          = local.post_cadt_lf_grants
      })
    }
  )
  type = "STANDARD"
}


