locals {
  lambda_path                     = "lambdas"
  env_name                        = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"
  db_name                         = local.is-production ? "g4s_cap_dw" : "test"
  load_sqs_max_receive_count      = 2
  load_mdss_sqs_max_receive_count = 8
}


#-----------------------------------------------------------------------------------
# S3 lambda function to perform zip file structure extraction into json for Athena
#-----------------------------------------------------------------------------------

module "output_file_structure_as_json_from_zip" {
  source                  = "./modules/lambdas"
  function_name           = "extract_metadata_from_atrium_unstructured"
  is_image                = true
  role_name               = aws_iam_role.extract_metadata_from_atrium_unstructured.name
  role_arn                = aws_iam_role.extract_metadata_from_atrium_unstructured.arn
  memory_size             = 1024
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : "dev"
  security_group_ids      = [aws_security_group.lambda_generic.id]
  subnet_ids              = data.aws_subnets.shared-private.ids
  environment_variables = {
    OUTPUT_BUCKET = module.s3-json-directory-structure-bucket.bucket.id
    SOURCE_BUCKET = module.s3-data-bucket.bucket.id
  }
}

#-----------------------------------------------------------------------------------
# Unzip single file
#-----------------------------------------------------------------------------------

module "unzip_single_file" {
  source                  = "./modules/lambdas"
  function_name           = "unzip_single_file"
  is_image                = true
  role_name               = aws_iam_role.unzip_single_file.name
  role_arn                = aws_iam_role.unzip_single_file.arn
  memory_size             = 2048
  timeout                 = 900
  security_group_ids      = [aws_security_group.lambda_generic.id]
  subnet_ids              = data.aws_subnets.shared-private.ids
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : "dev"
  environment_variables = {
    BUCKET_NAME        = module.s3-data-bucket.bucket.id
    EXPORT_BUCKET_NAME = module.s3-ears-sars-bucket.bucket.id
  }
}

#-----------------------------------------------------------------------------------
# Create pre signed url
#-----------------------------------------------------------------------------------

module "unzipped_presigned_url" {
  source                  = "./modules/lambdas"
  function_name           = "unzipped_presigned_url"
  is_image                = true
  role_name               = aws_iam_role.unzipped_presigned_url.name
  role_arn                = aws_iam_role.unzipped_presigned_url.arn
  memory_size             = 2048
  timeout                 = 900
  security_group_ids      = [aws_security_group.lambda_generic.id]
  subnet_ids              = data.aws_subnets.shared-private.ids
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : "dev"
}

#-----------------------------------------------------------------------------------
# Rotate IAM keys
#-----------------------------------------------------------------------------------

module "rotate_iam_key" {
  source                  = "./modules/lambdas"
  function_name           = "rotate_iam_key"
  is_image                = true
  role_name               = aws_iam_role.rotate_iam_keys.name
  role_arn                = aws_iam_role.rotate_iam_keys.arn
  memory_size             = 2048
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : "dev"
}

#-----------------------------------------------------------------------------------
# Virus scanning - definition upload
#-----------------------------------------------------------------------------------

module "virus_scan_definition_upload" {
  source        = "./modules/lambdas"
  function_name = "definition-upload"
  is_image      = true
  ecr_repo_name = "analytical-platform-ingestion-scan"
  function_tag  = "0.2.0"
  role_name     = aws_iam_role.virus_scan_definition_upload.name
  role_arn      = aws_iam_role.virus_scan_definition_upload.arn
  memory_size   = 2048
  timeout       = 900
  # security_group_ids      = [aws_security_group.lambda_generic.id]
  # subnet_ids              = data.aws_subnets.shared-private.ids
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  environment_variables = {
    MODE                         = "definition-upload",
    CLAMAV_DEFINITON_BUCKET_NAME = module.s3-clamav-definitions-bucket.bucket.id
  }
}

resource "aws_lambda_permission" "virus_scan_definition_upload_allow_eventbridge" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = module.virus_scan_definition_upload.lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.definition_update.arn
}

#-----------------------------------------------------------------------------------
# Virus scanning - file scan
#-----------------------------------------------------------------------------------

module "virus_scan_file" {
  source                         = "./modules/lambdas"
  function_name                  = "scan"
  is_image                       = true
  ecr_repo_name                  = "analytical-platform-ingestion-scan"
  function_tag                   = "v0.2.0-rc4"
  role_name                      = aws_iam_role.virus_scan_file.name
  role_arn                       = aws_iam_role.virus_scan_file.arn
  ephemeral_storage_size         = 10240
  memory_size                    = 2048
  timeout                        = 900
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  reserved_concurrent_executions = 1000
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  environment_variables = {
    MODE                         = "scan",
    CLAMAV_DEFINITON_BUCKET_NAME = module.s3-clamav-definitions-bucket.bucket.id
    LANDING_BUCKET_NAME          = module.s3-received-files-bucket.bucket.id
    QUARANTINE_BUCKET_NAME       = module.s3-quarantine-files-bucket.bucket.id
    PROCESSED_BUCKET_NAME        = module.s3-data-bucket.bucket.id
  }
}

#-----------------------------------------------------------------------------------
# Process live files
#-----------------------------------------------------------------------------------

module "fms_raw_file_formatter" {
  source                         = "./modules/lambdas"
  function_name                  = "fms_raw_file_formatter"
  image_name                     = "format_json_fms_data"
  is_image                       = true
  role_name                      = aws_iam_role.format_json_fms_data.name
  role_arn                       = aws_iam_role.format_json_fms_data.arn
  memory_size                    = 1024
  timeout                        = 900
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : "dev"
  reserved_concurrent_executions = 1000
  environment_variables = {
    DESTINATION_BUCKET = module.s3-raw-formatted-data-bucket.bucket.id
  }
}

module "mdss_raw_file_stager" {
  source                         = "./modules/lambdas"
  function_name                  = "mdss_raw_file_stager"
  image_name                     = "copy_data"
  is_image                       = true
  role_name                      = aws_iam_role.copy_mdss_data.name
  role_arn                       = aws_iam_role.copy_mdss_data.arn
  memory_size                    = 1024
  timeout                        = 900
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  reserved_concurrent_executions = 1000
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : "dev"
  environment_variables = {
    DESTINATION_BUCKET = module.s3-raw-formatted-data-bucket.bucket.id
  }
}

module "gems_raw_file_stager" {
  source                         = "./modules/lambdas"
  function_name                  = "gems_raw_file_stager"
  image_name                     = "copy_data"
  is_image                       = true
  role_name                      = aws_iam_role.copy_mdss_data.name
  role_arn                       = aws_iam_role.copy_mdss_data.arn
  memory_size                    = 1024
  timeout                        = 900
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  reserved_concurrent_executions = 1000
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : "dev"
  environment_variables = {
    DESTINATION_BUCKET = module.s3-raw-formatted-data-bucket.bucket.id
  }
}

#-----------------------------------------------------------------------------------
# Clean after MDSS load
#-----------------------------------------------------------------------------------

module "clean_after_dlt_load" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "clean_after_dlt_load"
  role_name                      = aws_iam_role.clean_after_dlt_load.name
  role_arn                       = aws_iam_role.clean_after_dlt_load.arn
  handler                        = "clean_after_dlt_load.handler"
  memory_size                    = 2048
  timeout                        = 900
  reserved_concurrent_executions = 100
  ephemeral_storage_size         = 10240
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids

  environment_variables = {
    CATALOG_ID      = data.aws_caller_identity.current.account_id
    LAMBDA_ROLE_ARN = aws_iam_role.clean_after_dlt_load.arn
  }
}

#-----------------------------------------------------------------------------------
# Calculate checksum
#-----------------------------------------------------------------------------------

variable "checksum_algorithm" {
  type        = string
  description = "Select Checksum Algorithm. Default and recommended choice is SHA256, however CRC32, CRC32C, SHA1 are also available."
  default     = "SHA256"
}

module "calculate_checksum" {
  source                  = "./modules/lambdas"
  is_image                = true
  function_name           = "calculate_checksum"
  role_name               = aws_iam_role.calculate_checksum.name
  role_arn                = aws_iam_role.calculate_checksum.arn
  handler                 = "calculate_checksum.handler"
  memory_size             = 4096
  timeout                 = 900
  security_group_ids      = [aws_security_group.lambda_generic.id]
  subnet_ids              = data.aws_subnets.shared-private.ids
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : "dev"
  environment_variables = {
    Checksum = var.checksum_algorithm
  }

}


#-----------------------------------------------------------------------------------
# Process FMS metadata
#-----------------------------------------------------------------------------------

module "fms_expected_file_processor" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "fms_expected_file_processor"
  image_name                     = "process_fms_metadata"
  role_name                      = aws_iam_role.process_fms_metadata.name
  role_arn                       = aws_iam_role.process_fms_metadata.arn
  handler                        = "process_fms_metadata.handler"
  memory_size                    = 10240
  timeout                        = 900
  reserved_concurrent_executions = 1000
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : "dev"
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  environment_variables = {
    SQS_QUEUE_URL                = aws_sqs_queue.format_fms_json_event_queue.id
    POWERTOOLS_METRICS_NAMESPACE = "FMSLiveFeed"
    POWERTOOLS_SERVICE_NAME      = "process-fms-metadata-lambda"
    SNS_TOPIC_ARN                = aws_sns_topic.emds_alerts.arn
    ENVIRONMENT_NAME             = local.environment_shorthand
  }
}

#-----------------------------------------------------------------------------------
# dlt load dms output
#-----------------------------------------------------------------------------------

module "load_dms_output" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "load_dms_output"
  role_name                      = aws_iam_role.load_dms_output.name
  role_arn                       = aws_iam_role.load_dms_output.arn
  handler                        = "load_dms_output.handler"
  memory_size                    = 10240
  timeout                        = 900
  reserved_concurrent_executions = 100
  ephemeral_storage_size         = 10240
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : "dev"
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  environment_variables = {
    ATHENA_QUERY_BUCKET = module.s3-athena-bucket.bucket.id
    ACCOUNT_NUMBER      = data.aws_caller_identity.current.account_id
    STAGING_BUCKET      = module.s3-create-a-derived-table-bucket.bucket.id
  }
}


#-----------------------------------------------------------------------------------
# dlt load mdss
#-----------------------------------------------------------------------------------

module "load_mdss_lambda" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "load_mdss"
  role_name                      = aws_iam_role.load_mdss.name
  role_arn                       = aws_iam_role.load_mdss.arn
  handler                        = "load_mdss.handler"
  memory_size                    = 10240
  timeout                        = 900
  reserved_concurrent_executions = 500
  ephemeral_storage_size         = 10240
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"
  cloudwatch_retention_days      = 7

  environment_variables = {
    ATHENA_QUERY_BUCKET                     = module.s3-athena-bucket.bucket.id
    ACCOUNT_NUMBER                          = data.aws_caller_identity.current.account_id
    STAGING_BUCKET                          = module.s3-create-a-derived-table-bucket.bucket.id
    ENVIRONMENT_NAME                        = local.environment_shorthand
    CLEANUP_QUEUE_URL                       = aws_sqs_queue.clean_dlt_load_queue.id
    MAX_RECEIVE_COUNT                       = tostring(local.load_mdss_sqs_max_receive_count)
    MDSS_MANIFEST_BUCKET                    = module.s3-metadata-bucket.bucket.id
    MDSS_MANIFEST_PREFIX                    = "mdss-manifest/current"
    STUCK_STARTED_MINUTES                   = "60"
    AUTO_REDRIVE_TRANSIENT_COOLDOWN_MINUTES = "60"
    AUTO_REDRIVE_UNKNOWN_COOLDOWN_MINUTES   = "60"
  }
}

#-----------------------------------------------------------------------------------
# dlt load gems
#-----------------------------------------------------------------------------------


module "load_gems_lambda" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "load_gems"
  role_name                      = aws_iam_role.load_gems.name
  role_arn                       = aws_iam_role.load_gems.arn
  handler                        = "load_gems.handler"
  memory_size                    = 10240
  timeout                        = 900
  reserved_concurrent_executions = 500
  ephemeral_storage_size         = 10240
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  cloudwatch_retention_days      = 7
  environment_variables = {
    ATHENA_QUERY_BUCKET     = module.s3-athena-bucket.bucket.id
    ACCOUNT_NUMBER          = data.aws_caller_identity.current.account_id
    STAGING_BUCKET          = module.s3-create-a-derived-table-bucket.bucket.id
    ENVIRONMENT_NAME        = local.environment_shorthand
    CLEANUP_QUEUE_URL       = aws_sqs_queue.clean_dlt_load_queue.id
    SNS_TOPIC_ARN           = aws_sns_topic.emds_alerts.arn
    MAX_RECEIVE_COUNT       = tostring(local.load_sqs_max_receive_count)
    SCHEMA_BUCKET           = module.s3-metadata-bucket.bucket.id
    SCHEMA_PATH             = "schemas/allied/gems/",
    MOD_PLAT_ACCOUNT_ALIAS  = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER = local.env_account_id
    GEMS_MANIFEST_BUCKET    = module.s3-metadata-bucket.bucket.id
    GEMS_MANIFEST_PREFIX    = "gems-manifest/current"
  }
}

#-----------------------------------------------------------------------------------
# dlt load fms
#-----------------------------------------------------------------------------------

module "load_fms_lambda" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "load_fms"
  role_name                      = aws_iam_role.load_fms.name
  role_arn                       = aws_iam_role.load_fms.arn
  handler                        = "load_fms.handler"
  memory_size                    = 10240
  timeout                        = 900
  reserved_concurrent_executions = 500
  ephemeral_storage_size         = 10240
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  cloudwatch_retention_days      = 7
  environment_variables = {
    ATHENA_QUERY_BUCKET     = module.s3-athena-bucket.bucket.id
    ACCOUNT_NUMBER          = data.aws_caller_identity.current.account_id
    STAGING_BUCKET          = module.s3-create-a-derived-table-bucket.bucket.id
    ENVIRONMENT_NAME        = local.environment_shorthand
    CLEANUP_QUEUE_URL       = aws_sqs_queue.clean_dlt_load_queue.id
    SNS_TOPIC_ARN           = aws_sns_topic.emds_alerts.arn
    MAX_RECEIVE_COUNT       = tostring(local.load_sqs_max_receive_count)
    SCHEMA_BUCKET           = module.s3-metadata-bucket.bucket.id
    SCHEMA_PATH             = "schemas/serco/fms/",
    MOD_PLAT_ACCOUNT_ALIAS  = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER = local.env_account_id
  }
}

#-----------------------------------------------------------------------------------
# dlt load csv
#-----------------------------------------------------------------------------------

module "load_historic_csv" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "load_historic_csv"
  role_name                      = aws_iam_role.load_historic_csv.name
  role_arn                       = aws_iam_role.load_historic_csv.arn
  handler                        = "load_historic_csv.handler"
  memory_size                    = 10240
  timeout                        = 900
  reserved_concurrent_executions = 500
  ephemeral_storage_size         = 10240
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  environment_variables = {
    ATHENA_QUERY_BUCKET = module.s3-athena-bucket.bucket.id
    ACCOUNT_NUMBER      = data.aws_caller_identity.current.account_id
    STAGING_BUCKET      = module.s3-create-a-derived-table-bucket.bucket.id
    ENVIRONMENT_NAME    = local.environment_shorthand
    DB_SUFFIX           = local.db_suffix
  }
}

#-----------------------------------------------------------------------------------
# Glue DB count metrics Lambda (publishes CloudWatch metric)
#-----------------------------------------------------------------------------------

module "glue_db_count_metrics" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "glue_db_count_metrics"
  role_name                      = aws_iam_role.glue_db_count_metrics.name
  role_arn                       = aws_iam_role.glue_db_count_metrics.arn
  handler                        = "glue_db_count_metrics.handler"
  memory_size                    = 1024
  timeout                        = 300
  reserved_concurrent_executions = 1
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.env_name
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids

  environment_variables = {
    METRIC_NAMESPACE = "EMDS/Glue"
    METRIC_NAME      = "GlueDatabaseCount"
    ENVIRONMENT      = local.environment_shorthand
  }
}

#-----------------------------------------------------------------------------------
# Schedule Glue DB count metrics Lambda
#-----------------------------------------------------------------------------------

resource "aws_cloudwatch_event_rule" "glue_db_count_metrics_schedule" {
  name                = "glue_db_count_metrics_schedule"
  description         = "Runs glue_db_count_metrics on a schedule to publish Glue database count"
  schedule_expression = "rate(5 minutes)"
}

resource "aws_cloudwatch_event_target" "glue_db_count_metrics_target" {
  rule = aws_cloudwatch_event_rule.glue_db_count_metrics_schedule.name
  arn  = module.glue_db_count_metrics.lambda_function_arn
}

resource "aws_lambda_permission" "glue_db_count_metrics_allow_eventbridge" {
  statement_id  = "AllowExecutionFromEventBridgeGlueDbCount"
  action        = "lambda:InvokeFunction"
  function_name = module.glue_db_count_metrics.lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.glue_db_count_metrics_schedule.arn
}



#-----------------------------------------------------------------------------------
# BackFill Data
#-----------------------------------------------------------------------------------
module "data_cutback" {
  count                   = local.is-development || local.is-production ? 1 : 0
  source                  = "./modules/lambdas"
  is_image                = true
  function_name           = "data_cutback"
  role_name               = aws_iam_role.data_cutback_iam_role[0].name
  role_arn                = aws_iam_role.data_cutback_iam_role[0].arn
  handler                 = "data_cutback.handler"
  memory_size             = 1024
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : "dev"

  environment_variables = {
    SOURCE_BUCKET = module.s3-dms-target-store-bucket.bucket.id
  }
}

#-----------------------------------------------------------------------------------
# Daily Live Feed Handover
#-----------------------------------------------------------------------------------

module "live_feed_daily_handover" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "live_feed_daily_handover"
  image_name                     = "mdss_daily_failure_digest"
  role_name                      = aws_iam_role.mdss_daily_failure_digest.name
  role_arn                       = aws_iam_role.mdss_daily_failure_digest.arn
  handler                        = "mdss_daily_failure_digest.handler"
  memory_size                    = 512
  timeout                        = 120
  reserved_concurrent_executions = 1
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  environment_variables = {
    SNS_TOPIC_ARN  = aws_sns_topic.emds_alerts.arn
    ENVIRONMENT    = local.environment_shorthand
    NAMESPACE      = "EMDS/MDSS"
    LOOKBACK_HOURS = "24"

    GITHUB_SECRET_ARN = module.live_feed_github_app.secret_arn
    GITHUB_OWNER      = "moj-analytical-services"
    GITHUB_REPOSITORY = "dmet-em"

    PAGERDUTY_SCHEDULE_ID      = local.em_active_rota_schedule.id
    PAGERDUTY_SCHEDULE_VERSION = local.em_active_rota_schedule.version
    PAGERDUTY_TIME_ZONE        = "Europe/London"

    LOAD_MDSS_QUEUE_NAME = module.load_mdss_event_queue.sqs_queue.name
    LOAD_FMS_QUEUE_NAME  = module.load_fms_event_queue.sqs_queue.name
    LOAD_GEMS_QUEUE_NAME = module.load_gems_event_queue.sqs_queue.name

    LOAD_MDSS_DLQ_NAME = module.load_mdss_event_queue.sqs_dlq.name
    CLEAN_DLT_DLQ_NAME = aws_sqs_queue.clean_dlt_load_dlq.name
    LOAD_FMS_DLQ_NAME  = module.load_fms_event_queue.sqs_dlq.name
    LOAD_GEMS_DLQ_NAME = module.load_gems_event_queue.sqs_dlq.name

    PROCESS_LANDING_BUCKET_FILES_FMS_GENERAL_DLQ_NAME  = local.live_feed_dlq_names.process_landing_bucket_files_fms_general
    PROCESS_LANDING_BUCKET_FILES_FMS_HO_DLQ_NAME       = local.live_feed_dlq_names.process_landing_bucket_files_fms_ho
    PROCESS_LANDING_BUCKET_FILES_FMS_SPECIALS_DLQ_NAME = local.live_feed_dlq_names.process_landing_bucket_files_fms_specials

    PROCESS_LANDING_BUCKET_FILES_MDSS_GENERAL_DLQ_NAME  = local.live_feed_dlq_names.process_landing_bucket_files_mdss_general
    PROCESS_LANDING_BUCKET_FILES_MDSS_HO_DLQ_NAME       = local.live_feed_dlq_names.process_landing_bucket_files_mdss_ho
    PROCESS_LANDING_BUCKET_FILES_MDSS_SPECIALS_DLQ_NAME = local.live_feed_dlq_names.process_landing_bucket_files_mdss_specials

    PROCESS_LANDING_BUCKET_FILES_GEMS_GENERAL_DLQ_NAME = local.live_feed_dlq_names.process_landing_bucket_files_gems_general

    SCAN_DLQ_NAME                   = local.live_feed_dlq_names.scan
    PROCESS_FMS_METADATA_DLQ_NAME   = local.live_feed_dlq_names.process_fms_metadata
    FORMAT_FMS_JSON_DLQ_NAME        = aws_sqs_queue.format_fms_json_event_dlq.name
    PUSH_DATA_EXPORT_TO_P1_DLQ_NAME = local.live_feed_dlq_names.push_data_export_to_p1

    LOAD_FMS_FUNCTION_NAME             = module.load_fms_lambda.lambda_function_name
    PROCESS_FMS_METADATA_FUNCTION_NAME = module.fms_expected_file_processor.lambda_function_name
    FORMAT_JSON_FMS_DATA_FUNCTION_NAME = module.fms_raw_file_formatter.lambda_function_name

    RECONCILIATION_STATE_BUCKET = module.s3-logging-bucket.bucket.id
    RECONCILIATION_STATE_PREFIX = "downstream-reconciliation"

    GITHUB_SECRET_ARN = module.live_feed_github_app.secret_arn
    GITHUB_OWNER      = "moj-analytical-services"
    GITHUB_REPOSITORY = "dmet-em"

    PAGERDUTY_SCHEDULE_ID      = local.em_active_rota_schedule.id
    PAGERDUTY_SCHEDULE_VERSION = local.em_active_rota_schedule.version
    PAGERDUTY_TIME_ZONE        = "Europe/London"

    MDSS_DASHBOARD_NAME = (
      "mdss-ops-${local.environment_shorthand}"
    )

    FMS_DASHBOARD_NAME = (
      "fms-ops-${local.environment_shorthand}"
    )

    GEMS_DASHBOARD_NAME = (
      "gems-ops-${local.environment_shorthand}"
    )

    LANDING_DASHBOARD_NAME = (
      "landing-ops-${local.environment_shorthand}"
    )

    DOWNSTREAM_RECONCILIATION_DASHBOARD_NAME = (
      "downstream-reconciliation-ops-${local.environment_shorthand}"
    )

    LAMBDAS_PRODUCTION_RUN_URL = "https://github.com/ministryofjustice/electronic-monitoring-data-lambda-functions/actions/workflows/push-to-ecr.yaml"
    CADT_DAILY_RUN_URL         = "https://github.com/moj-analytical-services/create-a-derived-table/actions/workflows/emds-live-workflow.yml"
    ROTA_GUIDE_URL             = "https://jubilant-adventure-g65j3om.pages.github.io/hmpps/electronic_monitoring/data_engineering_guides/rota_duties/"
    EARS_SARS_TALLY_URL        = "https://justiceuk.sharepoint.com/:x:/r/sites/EMExpansionProgrammeteam/_layouts/15/doc2.aspx?sourcedoc=%7B25644699-3837-4A02-9C09-020EF0ECA744%7D&file=Monthly%20Tally%20of%20EARs%20and%20SARs.xlsx&action=default&mobileredirect=true"
    OPEN_PRS_URL               = "https://github.com/ministryofjustice/electronic-monitoring-data/pulls"
  }
}

#-----------------------------------------------------------------------------------
# MDSS daily failure digest schedule (08:00 Europe/London) - EventBridge Scheduler
#-----------------------------------------------------------------------------------

resource "aws_iam_role" "mdss_daily_failure_digest_scheduler" {
  name = "mdss_daily_failure_digest_scheduler_role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect    = "Allow"
        Principal = { Service = "scheduler.amazonaws.com" }
        Action    = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy" "mdss_daily_failure_digest_scheduler_invoke" {
  name = "mdss_daily_failure_digest_scheduler_invoke_policy"
  role = aws_iam_role.mdss_daily_failure_digest_scheduler.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["lambda:InvokeFunction"]
        Resource = [module.live_feed_daily_handover.lambda_function_arn]
      }
    ]
  })
}

resource "aws_scheduler_schedule" "mdss_daily_failure_digest" {
  name        = "mdss_daily_failure_digest_0800"
  description = "Runs mdss_daily_failure_digest daily at 08:00 Europe/London"

  flexible_time_window {
    mode = "OFF"
  }

  schedule_expression          = "cron(0 8 * * ? *)"
  schedule_expression_timezone = "Europe/London"

  target {
    arn      = module.live_feed_daily_handover.lambda_function_arn
    role_arn = aws_iam_role.mdss_daily_failure_digest_scheduler.arn
  }
}

#-----------------------------------------------------------------------------------
# Iceberg Table Maint
#-----------------------------------------------------------------------------------

module "iceberg-table-maintenance" {
  count                   = local.is-development || local.is-preproduction ? 1 : 0
  source                  = "./modules/lambdas"
  is_image                = true
  function_name           = "iceberg_table_maintenance"
  role_name               = aws_iam_role.iceberg_table_maintenance_iam_role[0].name
  role_arn                = aws_iam_role.iceberg_table_maintenance_iam_role[0].arn
  handler                 = "iceberg_table_maintenance.handler"
  memory_size             = 1024
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  environment_variables = {
    ATHENA_QUERY_RESULTS_BUCKET = module.s3-athena-bucket.bucket.id
  }
}

# ------------------------------------------------------------------------------
# Lambda: cloudwatch_alarm_threader
# ------------------------------------------------------------------------------

module "cloudwatch_alarm_threader" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "cloudwatch_alarm_threader"
  role_name                      = aws_iam_role.cloudwatch_alarm_threader.name
  role_arn                       = aws_iam_role.cloudwatch_alarm_threader.arn
  handler                        = "cloudwatch_alarm_threader.handler"
  memory_size                    = 512
  timeout                        = 60
  reserved_concurrent_executions = 1

  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  production_dev = local.is-production ? "prod" : (
    local.is-preproduction ? "preprod" : (
      local.is-test ? "test" : "dev"
    )
  )

  environment_variables = {
    POWERTOOLS_LOG_LEVEL  = "INFO"
    SNS_TOPIC_ARN         = aws_sns_topic.emds_alerts.arn
    STATE_BUCKET          = local.alarm_thread_state_bucket
    STATE_PREFIX          = local.alarm_thread_state_prefix
    ENVIRONMENT           = local.environment_shorthand
    INCLUDE_REASON        = "true"
    ENABLE_CUSTOM_ACTIONS = "false"
    INCIDENT_QUEUE_URL    = aws_sqs_queue.live_feed_incident_events.id

    DEBOUNCE_QUEUE_URL = aws_sqs_queue.cloudwatch_alarm_debounce.id
    DEBOUNCE_SECONDS   = tostring(local.alarm_debounce_seconds)
    DEBOUNCE_BYPASS_ALARM_NAMES = jsonencode(
      local.alarm_debounce_bypass_names
    )

    RECONCILIATION_STATE_BUCKET = module.s3-logging-bucket.bucket.id
    RECONCILIATION_STATE_PREFIX = "downstream-reconciliation"

    GLUE_DB_JANITOR_STATE_MACHINE_ARN = (
      aws_sfn_state_machine.staging_db_janitor.arn
    )
    GLUE_DB_JANITOR_STALE_MINUTES = "60"
    GLUE_DB_JANITOR_BATCH_SIZE    = "2000"

    LANDING_DLQ_REDRIVER_STATE_MACHINE_ARN = (
      aws_sfn_state_machine.landing_dlq_redriver.arn
    )
    LANDING_DLQ_ALARM_NAMES = jsonencode(
      keys(local.landing_dlq_redriver_config)
    )
  }
}


#-----------------------------------------------------------------------------------
# Ears and Sars Request
#-----------------------------------------------------------------------------------
module "ears_sars_request" {
  count                   = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  source                  = "./modules/lambdas"
  is_image                = true
  ecr_repo_name           = "electronic-monitoring-ear-sars"
  function_name           = "ears_sars_request"
  role_name               = aws_iam_role.ears_sars_iam_role[0].name
  role_arn                = aws_iam_role.ears_sars_iam_role[0].arn
  handler                 = "ears_sars_request.handler"
  memory_size             = 1024
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : "dev"

  environment_variables = {
    SOURCE_BUCKET         = module.s3-dms-target-store-bucket.bucket.id
    LOGGING_BUCKET_NAME   = module.s3-logging-bucket.bucket.id
    UNSTRUCTURED_DATA_SFN = module.get_zipped_file_api.arn
  }
}


# ------------------------------------------------------------------------------
# Fan out fms tags
# ------------------------------------------------------------------------------

module "fms_validation_rejection_fanout" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "fms_validation_rejection_fanout"
  image_name                     = "fan_out_tags"
  role_name                      = aws_iam_role.fan_out_tags.name
  role_arn                       = aws_iam_role.fan_out_tags.arn
  handler                        = "fan_out_tags.handler"
  memory_size                    = 512
  timeout                        = 60
  reserved_concurrent_executions = 100

  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  security_group_ids = [aws_security_group.lambda_generic.id]
  subnet_ids         = data.aws_subnets.shared-private.ids

  environment_variables = {
    SQS_QUEUE_ARN = module.load_fms_event_queue.sqs_queue.url
  }
}

#-----------------------------------------------------------------------------------
# MDSS reconciler (scheduled redrive backstop)
#-----------------------------------------------------------------------------------

module "mdss_load_redrive_controller" {
  count                          = 1
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "mdss_load_redrive_controller"
  image_name                     = "mdss_load_redrive_controller"
  handler                        = "mdss_load_redrive_controller.handler"
  role_name                      = aws_iam_role.mdss_reconciler.name
  role_arn                       = aws_iam_role.mdss_reconciler.arn
  memory_size                    = 512
  timeout                        = 300
  reserved_concurrent_executions = 1

  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  security_group_ids = [aws_security_group.lambda_generic.id]
  subnet_ids         = data.aws_subnets.shared-private.ids

  environment_variables = {
    ENVIRONMENT_NAME                        = local.environment_shorthand
    SOURCE_BUCKET                           = module.s3-raw-formatted-data-bucket.bucket.id
    LOAD_MDSS_QUEUE_URL                     = module.load_mdss_event_queue.sqs_queue.id
    MDSS_MANIFEST_BUCKET                    = module.s3-metadata-bucket.bucket.id
    MDSS_MANIFEST_PREFIX                    = "mdss-manifest/current"
    LOOKBACK_DAYS                           = "2"
    MIN_OBJECT_AGE_MINUTES                  = "10"
    STUCK_STARTED_MINUTES                   = "60"
    AUTO_REDRIVE_TRANSIENT_COOLDOWN_MINUTES = "60"
    AUTO_REDRIVE_UNKNOWN_COOLDOWN_MINUTES   = "60"
    AUTO_REDRIVE_TRANSIENT_MAX_ATTEMPTS     = "2"
    AUTO_REDRIVE_UNKNOWN_MAX_ATTEMPTS       = "1"
  }
}

#-----------------------------------------------------------------------------------
# MDSS received-files reconciler (scheduled scan backstop)
#-----------------------------------------------------------------------------------

module "mdss_received_files_reconciler" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "mdss_received_files_reconciler"
  image_name                     = "mdss_received_files_reconciler"
  handler                        = "mdss_received_files_reconciler.handler"
  role_name                      = aws_iam_role.mdss_received_files_reconciler.name
  role_arn                       = aws_iam_role.mdss_received_files_reconciler.arn
  memory_size                    = 512
  timeout                        = 300
  reserved_concurrent_executions = 1

  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  security_group_ids = [aws_security_group.lambda_generic.id]
  subnet_ids         = data.aws_subnets.shared-private.ids

  environment_variables = {
    ENVIRONMENT_NAME              = local.environment_shorthand
    RECEIVED_FILES_BUCKET         = module.s3-received-files-bucket.bucket.id
    SCAN_QUEUE_URL                = module.virus_scan_file_sqs.sqs_queue.id
    MDSS_RECEIVED_MANIFEST_BUCKET = module.s3-metadata-bucket.bucket.id
    MDSS_RECEIVED_MANIFEST_PREFIX = "mdss-received-manifest/current"
    MDSS_PREFIX                   = "allied/mdss/"
    MIN_OBJECT_AGE_MINUTES        = "20"
    REDRIVE_COOLDOWN_MINUTES      = "10"
    MAX_REDRIVE_ATTEMPTS          = "2"
  }
}

#-----------------------------------------------------------------------------------
# Create P1 Export
#-----------------------------------------------------------------------------------

module "create_p1_export" {
  source                         = "./modules/lambdas"
  is_image                       = true
  image_name                     = "export_em_data_p1"
  function_name                  = "create_p1_export"
  role_name                      = module.create_p1_export_iam_role.name
  role_arn                       = module.create_p1_export_iam_role.arn
  memory_size                    = 512
  timeout                        = 300
  reserved_concurrent_executions = 2

  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  security_group_ids = [aws_security_group.lambda_generic.id]
  subnet_ids         = data.aws_subnets.shared-private.ids

  environment_variables = {
    MOD_PLAT_ACCOUNT_ALIAS  = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER = local.env_account_id
  }

}

#-----------------------------------------------------------------------------------
# Update P1 Export
#-----------------------------------------------------------------------------------

module "update_p1_export" {
  count                          = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "update_p1_export"
  role_name                      = module.update_p1_export_iam_role[0].name
  role_arn                       = module.update_p1_export_iam_role[0].arn
  memory_size                    = 512
  timeout                        = 300
  reserved_concurrent_executions = 2

  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  security_group_ids = [aws_security_group.lambda_generic.id]
  subnet_ids         = data.aws_subnets.shared-private.ids

  environment_variables = {
    MOD_PLAT_ACCOUNT_ALIAS  = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER = local.env_account_id
  }

}

#-----------------------------------------------------------------------------------
# Staging DB janitor
#-----------------------------------------------------------------------------------

module "staging_db_janitor" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "staging_db_janitor"
  role_name                      = aws_iam_role.staging_db_janitor.name
  role_arn                       = aws_iam_role.staging_db_janitor.arn
  handler                        = "staging_db_janitor.handler"
  memory_size                    = 1024
  timeout                        = 900
  reserved_concurrent_executions = 1

  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  production_dev = local.is-production ? "prod" : (
    local.is-preproduction ? "preprod" : (
      local.is-test ? "test" : "dev"
    )
  )

  security_group_ids = [aws_security_group.lambda_generic.id]
  subnet_ids         = data.aws_subnets.shared-private.ids

  environment_variables = {
    POWERTOOLS_LOG_LEVEL  = "INFO"
    SNS_TOPIC_ARN         = aws_sns_topic.emds_alerts.arn
    ENVIRONMENT           = local.environment_shorthand
    STAGING_BUCKET        = module.s3-create-a-derived-table-bucket.bucket.id
    CATALOG_ID            = data.aws_caller_identity.current.account_id
    LAMBDA_ROLE_ARN       = aws_iam_role.staging_db_janitor.arn
    STALE_MINUTES         = "60"
    MAX_DATABASES_PER_RUN = "2000"
    STATE_BUCKET          = local.alarm_thread_state_bucket
    STATE_PREFIX          = local.alarm_thread_state_prefix
  }
}

# ------------------------------------------------------------------------------
# Lambda: landing_dlq_redriver
# ------------------------------------------------------------------------------

module "landing_file_dlq_redriver" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "landing_file_dlq_redriver"
  image_name                     = "landing_dlq_redriver"
  role_name                      = aws_iam_role.landing_dlq_redriver.name
  role_arn                       = aws_iam_role.landing_dlq_redriver.arn
  handler                        = "landing_dlq_redriver.handler"
  memory_size                    = 512
  timeout                        = 300
  reserved_concurrent_executions = 1

  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  production_dev = local.is-production ? "prod" : (
    local.is-preproduction ? "preprod" : (
      local.is-test ? "test" : "dev"
    )
  )

  security_group_ids = [aws_security_group.lambda_generic.id]
  subnet_ids         = data.aws_subnets.shared-private.ids

  environment_variables = {
    POWERTOOLS_LOG_LEVEL = "INFO"

    SNS_TOPIC_ARN = aws_sns_topic.emds_alerts.arn
    ENVIRONMENT   = local.environment_shorthand
    STATE_BUCKET  = local.alarm_thread_state_bucket
    STATE_PREFIX  = local.alarm_thread_state_prefix

    LANDING_DLQ_CONFIG = jsonencode(local.landing_dlq_redriver_config)

    MAX_MESSAGES_PER_RUN                   = "50"
    MAX_BATCHES_PER_EXECUTION              = "20"
    DLQ_RECEIVE_VISIBILITY_TIMEOUT_SECONDS = "30"
    LEGACY_UNKNOWN_RETRY_POLICY            = "retry_once"
    AUTO_RETRY_MAX_ATTEMPTS                = "2"
    RETRY_ONCE_MAX_ATTEMPTS                = "1"
  }
}

#-----------------------------------------------------------------------------------
# lambda merge loads - staged_mdss__position, staged_mdss__event, acquisitive_crime__position, data_insights__position
#-----------------------------------------------------------------------------------

module "merge_mdss_staged_event" {
  count                          = 1
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "merge_mdss_staged_event"
  role_name                      = aws_iam_role.merge_load_event.name
  role_arn                       = aws_iam_role.merge_load_event.arn
  handler                        = "merge_mdss_staged_event.handler"
  memory_size                    = 1024
  timeout                        = 900
  reserved_concurrent_executions = 1
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  cloudwatch_retention_days      = 7
  environment_variables = {
    MOD_PLAT_ACCOUNT_ALIAS  = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER = local.env_account_id
  }
}

module "merge_mdss_staged_position" {
  count                          = 1
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "merge_mdss_staged_position"
  role_name                      = aws_iam_role.merge_load_position.name
  role_arn                       = aws_iam_role.merge_load_position.arn
  handler                        = "merge_mdss_staged_position.handler"
  memory_size                    = 1024
  timeout                        = 900
  reserved_concurrent_executions = 1
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  cloudwatch_retention_days      = 7
  environment_variables = {
    MOD_PLAT_ACCOUNT_ALIAS  = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER = local.env_account_id
  }
}

module "merge_ac_position" {
  count                          = 1
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "merge_ac_position"
  role_name                      = aws_iam_role.merge_load_ac.name
  role_arn                       = aws_iam_role.merge_load_ac.arn
  handler                        = "merge_ac_position.handler"
  memory_size                    = 1024
  timeout                        = 900
  reserved_concurrent_executions = 1
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  cloudwatch_retention_days      = 7
  environment_variables = {
    MOD_PLAT_ACCOUNT_ALIAS  = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER = local.env_account_id
  }
}

#-----------------------------------------------------------------------------------
# EMDI test tag allowlist
#-----------------------------------------------------------------------------------

resource "aws_secretsmanager_secret" "emdi_test_tag_allowlist" {
  #checkov:skip=CKV2_AWS_57: Allowlist identifiers are updated manually when required
  #checkov:skip=CKV_AWS_149: AWS managed encryption is sufficient for this test secret
  count = local.is-test ? 1 : 0

  name                    = "emdi-test-tag-allowlist-${local.environment_shorthand}"
  description             = "Approved EMDI test tag identifiers"
  recovery_window_in_days = 7

  tags = local.tags
}

module "merge_emdi_position" {
  count                          = 1
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "merge_emdi_position"
  role_name                      = aws_iam_role.merge_load_emdi.name
  role_arn                       = aws_iam_role.merge_load_emdi.arn
  handler                        = "merge_emdi_position.handler"
  memory_size                    = 1024
  timeout                        = 900
  reserved_concurrent_executions = 1
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids
  cloudwatch_retention_days      = 7
  environment_variables = merge(
    {
      MOD_PLAT_ACCOUNT_ALIAS  = terraform.workspace
      MOD_PLAT_ACCOUNT_NUMBER = local.env_account_id
    },
    local.is-test ? {
      EMDI_TEST_TAG_ALLOWLIST_SECRET_ARN = aws_secretsmanager_secret.emdi_test_tag_allowlist[0].arn
    } : {},
  )
}

#-----------------------------------------------------------------------------------
# Macie Unstrucutred Job
#-----------------------------------------------------------------------------------

module "macie-unstructured-jobs" {
  count                   = local.is-development ? 1 : 0
  source                  = "./modules/lambdas"
  is_image                = true
  function_name           = "macie_unstructured_jobs"
  role_name               = aws_iam_role.macie_unstructured_job_iam_role[0].name
  role_arn                = aws_iam_role.macie_unstructured_job_iam_role[0].arn
  handler                 = "macie_unstructured_jobs.handler"
  memory_size             = 1024
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  environment_variables = {
    BUCKET      = module.s3-data-bucket.bucket.id
    IDENTIFIERS = aws_macie2_custom_data_identifier.subject_id.id
  }
}

#-----------------------------------------------------------------------------------
# Specials Ingestion
#-----------------------------------------------------------------------------------

module "specials-ingestion" {
  count                   = local.is-development || local.is-production ? 1 : 0
  source                  = "./modules/lambdas"
  is_image                = true
  function_name           = "specials_ingestion"
  role_name               = aws_iam_role.ingest_specials_data.name
  role_arn                = aws_iam_role.ingest_specials_data.arn
  handler                 = "specials_ingestion.handler"
  memory_size             = 1024
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  environment_variables = {
    SOURCE_BUCKET         = module.s3-json-directory-structure-bucket.bucket.id
    ATHENA_RESULTS_BUCKET = module.s3-athena-bucket.bucket.id
    ACCOUNT_NUMBER        = data.aws_caller_identity.current.account_id
    STAGING_BUCKET        = module.s3-create-a-derived-table-bucket.bucket.id
  }
}


#-----------------------------------------------------------------------------------
# Control Lambda for File Shredding Batch
#-----------------------------------------------------------------------------------

module "gdpr_unstructured_control_lambda" {
  count                   = local.is-test ? 0 : 1
  source                  = "./modules/lambdas"
  is_image                = true
  function_name           = "gdpr_unstructured_control_lambda"
  role_name               = aws_iam_role.gdpr_unstructured_control_lambda_iam_role[0].name
  role_arn                = aws_iam_role.gdpr_unstructured_control_lambda_iam_role[0].arn
  handler                 = "gdpr_unstructured_control_lambda.handler"
  memory_size             = 10240
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  environment_variables = {
    ENVIRONMENT_BUCKET          = module.s3-data-bucket.bucket.id
    GDPR_AUDIT_BUCKET           = module.s3-gdpr-audit-bucket.bucket.id
    ATHENA_QUERY_RESULTS_BUCKET = module.s3-athena-bucket.bucket.id
    ENVIRONMENT_NAME            = local.environment_shorthand
  }
}

#-----------------------------------------------------------------------------------
# Write EAR/SAR data to SharePoint
#-----------------------------------------------------------------------------------

module "write_to_sharepoint" {
  count                   = local.is-test ? 0 : 1
  source                  = "./modules/lambdas"
  is_image                = true
  function_name           = "write_to_sharepoint"
  role_name               = aws_iam_role.write_to_sharepoint[0].name
  role_arn                = aws_iam_role.write_to_sharepoint[0].arn
  handler                 = "write_to_sharepoint.handler"
  memory_size             = 10240
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  environment_variables = {
    SECRET_AZURE_TENANT_ID     = jsondecode(data.aws_secretsmanager_secret_version.entra_app_details[0].secret_string)["tenant_id"]
    SECRET_AZURE_CLIENT_ID     = jsondecode(data.aws_secretsmanager_secret_version.entra_app_details[0].secret_string)["client_id"]
    SECRET_AZURE_CLIENT_SECRET = jsondecode(data.aws_secretsmanager_secret_version.entra_app_details[0].secret_string)["client_secret"]
  }
}


#-----------------------------------------------------------------------------------
# Trigger cadt ecs job
#-----------------------------------------------------------------------------------

module "trigger_cadt" {
  source                  = "./modules/lambdas"
  is_image                = true
  function_name           = "trigger_cadt"
  role_name               = module.trigger_cadt_iam.name
  role_arn                = module.trigger_cadt_iam.arn
  handler                 = "trigger_cadt.handler"
  memory_size             = 10240
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  environment_variables = {
    CLUSTER_NAME           = aws_ecs_cluster.cadt.name
    TASK_DEFINITION_FAMILY = "create-a-derived-table"
    SUBNET_IDS             = jsonencode(data.aws_subnets.shared-private.ids)
    SECURITY_GROUPS        = jsonencode([aws_security_group.gdpr_batch_sg[0].id])
    ENVIRONMENT_NAME       = local.environment_shorthand
  }
}

#-----------------------------------------------------------------------------------
# Poll cadt ecs job
#-----------------------------------------------------------------------------------

module "poll_cadt" {
  source                  = "./modules/lambdas"
  is_image                = true
  function_name           = "poll_cadt"
  role_name               = module.poll_cadt_iam.name
  role_arn                = module.poll_cadt_iam.arn
  handler                 = "poll_cadt.handler"
  memory_size             = 10240
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"

  environment_variables = {
    CLUSTER_NAME = aws_ecs_cluster.cadt.name
  }
}


# ------------------------------------------------------------------------------
# Live-feed incident manager
# ------------------------------------------------------------------------------

locals {
  live_feed_pagerduty_to_github = {
    PEYIF4Q = "matt-heery"
    PSYDXO9 = "kraihanmoj"
    PLV2QS6 = "lucy-astley-jones"
    PREPU2L = "mrixson-moj"
    PY6LVCP = "gwionap"
    PYPRPTZ = "joelpaull"
  }
}

module "live_feed_github_app" {
  source  = "terraform-aws-modules/secrets-manager/aws"
  version = "1.3.1"

  name = "live-feed-github-app-${local.environment_shorthand}"

  description = (
    "GitHub App credentials for live-feed incident automation"
  )

  recovery_window_in_days = 7

  ignore_secret_changes = true
  secret_string         = jsonencode({})

  tags = local.tags
}

module "live_feed_incident_manager" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "live_feed_incident_manager"
  role_name                      = aws_iam_role.live_feed_incident_manager.name
  role_arn                       = aws_iam_role.live_feed_incident_manager.arn
  handler                        = "live_feed_incident_manager.handler"
  memory_size                    = 512
  timeout                        = 60
  reserved_concurrent_executions = 2

  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  production_dev = local.is-production ? "prod" : (
    local.is-preproduction ? "preprod" : (
      local.is-test ? "test" : "dev"
    )
  )

  environment_variables = {
    ENVIRONMENT             = local.environment_shorthand
    POWERTOOLS_LOG_LEVEL    = "INFO"
    POWERTOOLS_SERVICE_NAME = "live-feed-incident-manager"

    GITHUB_SECRET_ARN     = module.live_feed_github_app.secret_arn
    GITHUB_OWNER          = "moj-analytical-services"
    GITHUB_REPOSITORY     = "dmet-em"
    GITHUB_PROJECT_NUMBER = "290"
    GITHUB_ISSUE_TYPE     = "Bug"

    GITHUB_PROJECT_STATUS_FIELD    = "Status"
    GITHUB_PROJECT_PRIORITY_FIELD  = "Priority"
    GITHUB_PROJECT_SPRINT_FIELD    = "Sprint"
    GITHUB_PROJECT_TODO_OPTION     = "👀 To do"
    GITHUB_PROJECT_DONE_OPTION     = "✅ Done"
    GITHUB_PROJECT_PRIORITY_OPTION = "🚨 Urgent"

    PAGERDUTY_SCHEDULE_ID      = local.em_active_rota_schedule.id
    PAGERDUTY_SCHEDULE_VERSION = local.em_active_rota_schedule.version
    PAGERDUTY_TIME_ZONE        = "Europe/London"
    PAGERDUTY_TO_GITHUB = jsonencode(
      local.live_feed_pagerduty_to_github
    )

    INCIDENT_STATE_BUCKET = local.alarm_thread_state_bucket
    INCIDENT_STATE_PREFIX = "incident-automation/episodes"
    AWS_ACCOUNT_ID        = data.aws_caller_identity.current.account_id

    ENVIRONMENT_SNS_TOPIC_ARN = aws_sns_topic.emds_alerts.arn
    OPERATIONAL_SNS_TOPIC_ARN = (
      aws_sns_topic.operational_incident_updates.arn
    )
  }
}

#-----------------------------------------------------------------------------------
# Trigger cpr integration
#-----------------------------------------------------------------------------------

module "trigger_api_integration" {
  count                   = 1
  source                  = "./modules/lambdas"
  is_image                = true
  function_name           = "trigger_cpr_job"
  role_name               = module.trigger_cpr_job_iam_role.name
  role_arn                = module.trigger_cpr_job_iam_role.arn
  handler                 = "trigger_cpr_job.handler"
  memory_size             = 10240
  timeout                 = 900
  core_shared_services_id = local.environment_management.account_ids["core-shared-services-production"]
  production_dev          = local.is-production ? "prod" : local.is-preproduction ? "preprod" : local.is-test ? "test" : "dev"
  security_group_ids      = [aws_security_group.lambda_cp_sg.id]
  subnet_ids              = data.aws_subnets.shared-private.ids

  environment_variables = {
    API_BASE_URL     = local.is-development || local.is-test ? "https://electronic-monitoring-data-person-match-api-dev.internal-non-prod.cloud-platform.service.justice.gov.uk" : local.is-preproduction ? "https://electronic-monitoring-data-person-match-api-preprod.internal-non-prod.cloud-platform.service.justice.gov.uk" : "https://electronic-monitoring-data-person-match-api.internal.cloud-platform.service.justice.gov.uk"
    ENVIRONMENT_NAME = local.environment_shorthand
  }
}

# ------------------------------------------------------------------------------
# AC readiness health
# ------------------------------------------------------------------------------

module "ac_readiness_health" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "ac_readiness_health"
  role_name                      = aws_iam_role.ac_readiness_health.name
  role_arn                       = aws_iam_role.ac_readiness_health.arn
  handler                        = "ac_readiness_health.handler"
  memory_size                    = 256
  timeout                        = 10
  reserved_concurrent_executions = 5

  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  production_dev = local.is-production ? "prod" : (
    local.is-preproduction ? "preprod" : (
      local.is-test ? "test" : "dev"
    )
  )

  cloudwatch_retention_days = 7

  environment_variables = {
    ENVIRONMENT_NAME            = local.environment_shorthand
    POWERTOOLS_LOG_LEVEL        = "INFO"
    POWERTOOLS_SERVICE_NAME     = "ac-readiness-health"
    RECONCILIATION_STATE_BUCKET = module.s3-logging-bucket.bucket.id
    RECONCILIATION_STATE_PREFIX = "downstream-reconciliation"
  }
}

# ------------------------------------------------------------------------------
# Rota personal digest
# ------------------------------------------------------------------------------

module "rota_personal_digest" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "rota_personal_digest"
  role_name                      = aws_iam_role.rota_personal_digest.name
  role_arn                       = aws_iam_role.rota_personal_digest.arn
  handler                        = "rota_personal_digest.handler"
  memory_size                    = 512
  timeout                        = 60
  reserved_concurrent_executions = 1

  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  production_dev = local.is-production ? "prod" : (
    local.is-preproduction ? "preprod" : (
      local.is-test ? "test" : "dev"
    )
  )

  environment_variables = {
    ENVIRONMENT             = local.environment_shorthand
    POWERTOOLS_LOG_LEVEL    = "INFO"
    POWERTOOLS_SERVICE_NAME = "rota-personal-digest"

    GITHUB_SECRET_ARN = module.live_feed_github_app.secret_arn
    GITHUB_OWNER      = "moj-analytical-services"
    GITHUB_REPOSITORY = "dmet-em"

    PAGERDUTY_SCHEDULE_ID      = local.em_active_rota_schedule.id
    PAGERDUTY_SCHEDULE_VERSION = local.em_active_rota_schedule.version
    PAGERDUTY_TIME_ZONE        = "Europe/London"
    PAGERDUTY_TO_GITHUB = jsonencode(
      local.live_feed_pagerduty_to_github
    )
    PAGERDUTY_TO_SLACK = jsonencode(
      local.live_feed_pagerduty_to_slack
    )

    SLACK_SECRET_ARN = module.rota_personal_digest_slack.secret_arn
  }
}

#-----------------------------------------------------------------------------------
# FMS validation reporter
#-----------------------------------------------------------------------------------

module "fms_validation_reporter" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "fms_validation_reporter"
  role_name                      = aws_iam_role.fms_validation_reporter.name
  role_arn                       = aws_iam_role.fms_validation_reporter.arn
  handler                        = "fms_validation_reporter.handler"
  memory_size                    = 512
  timeout                        = 300
  reserved_concurrent_executions = 1
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.env_name

  security_group_ids = [aws_security_group.lambda_generic.id]
  subnet_ids         = data.aws_subnets.shared-private.ids

  cloudwatch_retention_days = 7

  environment_variables = {
    ATHENA_DATABASE           = "serco_fms"
    ATHENA_RESULT_BUCKET_NAME = "athena-query-results"
    ATHENA_WORKGROUP          = "${local.env_account_id}-default"
    FAILURE_AUDIT_TABLE       = "fms_validation_failure_audit"
    RELOAD_AUDIT_TABLE        = "fms_validation_reload_audit"
    SNS_TOPIC_ARN             = aws_sns_topic.emds_alerts.arn
    MOD_PLAT_ACCOUNT_ALIAS    = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER   = local.env_account_id
    POWERTOOLS_LOG_LEVEL      = "INFO"
    POWERTOOLS_SERVICE_NAME   = "fms-validation-reporter"
  }
}

#-----------------------------------------------------------------------------------
# Live feed specials remediator
#-----------------------------------------------------------------------------------

module "live_feed_specials_remediator" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "live_feed_specials_remediator"
  role_name                      = aws_iam_role.specials_remediation.name
  role_arn                       = aws_iam_role.specials_remediation.arn
  handler                        = "live_feed_specials_remediator.handler"
  memory_size                    = 2048
  timeout                        = 900
  reserved_concurrent_executions = 1

  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  production_dev = local.env_name

  security_group_ids = [
    aws_security_group.lambda_generic.id,
  ]

  subnet_ids = data.aws_subnets.shared-private.ids

  cloudwatch_retention_days = 7

  environment_variables = {
    ACCOUNT_NUMBER        = data.aws_caller_identity.current.account_id
    ATHENA_RESULTS_BUCKET = module.s3-athena-bucket.bucket.id
    ATHENA_WORKGROUP      = aws_athena_workgroup.default.name
    ENVIRONMENT_NAME      = local.environment_shorthand
    MAX_ARCHIVE_ROWS      = "100000"
    POWERTOOLS_LOG_LEVEL  = "INFO"
    REMEDIATION_BUCKET    = module.s3-logging-bucket.bucket.id
    REMEDIATION_PREFIX    = local.specials_remediation_prefix
  }
}

# ------------------------------------------------------------------------------
# Lake Formation permission granter
# Apply reusable database and table grants through AWS managed service APIs.
# ------------------------------------------------------------------------------

module "lake_formation_permission_granter" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "lake_formation_permission_granter"
  role_name                      = aws_iam_role.lake_formation_permission_granter.name
  role_arn                       = aws_iam_role.lake_formation_permission_granter.arn
  handler                        = "lake_formation_permission_granter.handler"
  memory_size                    = 512
  timeout                        = 60
  reserved_concurrent_executions = 1
  cloudwatch_retention_days      = 7

  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  production_dev = local.is-production ? "prod" : (
    local.is-preproduction ? "preprod" : (
      local.is-test ? "test" : "dev"
    )
  )

  environment_variables = {
    CATALOG_ID              = data.aws_caller_identity.current.account_id
    ENVIRONMENT_NAME        = local.environment_shorthand
    POWERTOOLS_LOG_LEVEL    = "INFO"
    POWERTOOLS_SERVICE_NAME = "lake-formation-permission-granter"
  }
}

# ------------------------------------------------------------------------------
# Downstream position reconciliation
# Planner uses AWS managed service APIs and does not require private VPC access.
# ------------------------------------------------------------------------------

module "merge_redrive_planner" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "merge_redrive_planner"
  image_name                     = "merge_redrive_planner"
  role_name                      = aws_iam_role.merge_redrive_planner.name
  role_arn                       = aws_iam_role.merge_redrive_planner.arn
  handler                        = "merge_redrive_planner.handler"
  memory_size                    = 1024
  timeout                        = 900
  reserved_concurrent_executions = 6
  cloudwatch_retention_days      = 7

  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  production_dev = local.is-production ? "prod" : (
    local.is-preproduction ? "preprod" : (
      local.is-test ? "test" : "dev"
    )
  )

  environment_variables = {
    POWERTOOLS_LOG_LEVEL = "INFO"

    ENVIRONMENT_NAME             = local.environment_shorthand
    ATHENA_RESULTS_BUCKET        = module.s3-athena-bucket.bucket.id
    ATHENA_WORKGROUP             = aws_athena_workgroup.downstream_reconciliation.name
    RECONCILIATION_STATE_BUCKET  = module.s3-logging-bucket.bucket.id
    RECONCILIATION_STATE_PREFIX  = "downstream-reconciliation"
    RECONCILIATION_CONTROL_TABLE = aws_dynamodb_table.downstream_reconciliation_control.name
    SNS_TOPIC_ARN                = aws_sns_topic.emds_alerts.arn

    AUDIT_STATE_MACHINE_ARN = (
      "arn:aws:states:${data.aws_region.current.name}:${local.env_account_id}:stateMachine:downstream-reconciliation-audit"
    )

    CADT_ECS_CLUSTER_NAME = aws_ecs_cluster.cadt.name
    CADT_ECS_TASK_FAMILY  = aws_ecs_task_definition.create_a_derived_table.family
    CADT_ARTEFACT_BUCKET  = module.s3-create-a-derived-table-bucket.bucket.id
    CADT_RUN_RESULTS_PREFIX = (
      "em_data_artefacts/${local.environment_shorthand}/run_artifacts/cadet-em-${local.environment_shorthand}/latest/target"
    )

    STAGED_RECONCILIATION_STATE_MACHINE_ARN = (
      "arn:aws:states:${data.aws_region.current.name}:${local.env_account_id}:stateMachine:merge_into_mdss_staged_position"
    )
    AC_RECONCILIATION_STATE_MACHINE_ARN = (
      "arn:aws:states:${data.aws_region.current.name}:${local.env_account_id}:stateMachine:merge_into_ac_position"
    )
    EMDI_RECONCILIATION_STATE_MACHINE_ARN = (
      "arn:aws:states:${data.aws_region.current.name}:${local.env_account_id}:stateMachine:merge_into_emdi_position"
    )

    POSITION_LOOKBACK_HOURS              = "24"
    ACTIVATION_LOOKBACK_HOURS            = "24"
    RECONCILIATION_STALE_MINUTES         = "30"
    MAX_AUTOMATIC_REPLAY_ROWS_PER_DATE   = "50000"
    MAX_AUTOMATIC_REPLAY_ROWS            = "250000"
    MAX_AUTOMATIC_REPLAY_DATES           = "20"
    MAX_REPLAY_ROWS_PER_CHUNK            = "250000"
    MAX_AUTOMATIC_REPLAY_CHUNKS          = "20"
    ROLLING_REVIEW_THRESHOLD_ROWS        = "2000000"
    HISTORICAL_REVIEW_THRESHOLD_ROWS     = "2000000"
    ROLLING_RECOVERY_EXIT_ROWS           = "250000"
    MAX_ROLLING_ITERATIONS_PER_EXECUTION = "20"
    RECOVERY_LEASE_SECONDS               = "1800"
    ATHENA_MAX_POLL_SECONDS              = "840"

    AUDIT_DEEP_DAYS_PER_RUN     = "7"
    AUDIT_ROLLING_GUARD_MINUTES = "20"
    ROLLING_INTERVAL_HOURS      = "4"
    STAGED_ROLLING_MINUTE       = "0"
    AC_ROLLING_MINUTE           = "10"
    EMDI_ROLLING_MINUTE         = "20"
  }
}

module "merge_redrive_approval" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "merge_redrive_approval"
  image_name                     = "merge_redrive_approval"
  role_name                      = aws_iam_role.merge_redrive_approval.name
  role_arn                       = aws_iam_role.merge_redrive_approval.arn
  handler                        = "merge_redrive_approval.handler"
  memory_size                    = 512
  timeout                        = 60
  reserved_concurrent_executions = 2
  cloudwatch_retention_days      = 7

  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  production_dev = local.is-production ? "prod" : (
    local.is-preproduction ? "preprod" : (
      local.is-test ? "test" : "dev"
    )
  )

  environment_variables = {
    ENVIRONMENT_NAME             = local.environment_shorthand
    RECONCILIATION_STATE_BUCKET  = module.s3-logging-bucket.bucket.id
    RECONCILIATION_STATE_PREFIX  = "downstream-reconciliation"
    RECONCILIATION_CONTROL_TABLE = aws_dynamodb_table.downstream_reconciliation_control.name
    RECOVERY_LEASE_SECONDS       = "1800"
  }
}

# ------------------------------------------------------------------------------
# Rota channel notifier
# ------------------------------------------------------------------------------

module "rota_channel_notifier" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "rota_channel_notifier"
  role_name                      = aws_iam_role.rota_channel_notifier.name
  role_arn                       = aws_iam_role.rota_channel_notifier.arn
  handler                        = "rota_channel_notifier.handler"
  memory_size                    = 512
  timeout                        = 60
  reserved_concurrent_executions = 1

  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  production_dev = local.is-production ? "prod" : (
    local.is-preproduction ? "preprod" : (
      local.is-test ? "test" : "dev"
    )
  )

  environment_variables = {
    ENVIRONMENT             = local.environment_shorthand
    POWERTOOLS_LOG_LEVEL    = "INFO"
    POWERTOOLS_SERVICE_NAME = "rota-channel-notifier"

    PAGERDUTY_SECRET_ARN       = module.live_feed_github_app.secret_arn
    PAGERDUTY_SCHEDULE_ID      = local.em_active_rota_schedule.id
    PAGERDUTY_SCHEDULE_VERSION = local.em_active_rota_schedule.version
    PAGERDUTY_TIME_ZONE        = "Europe/London"

    SLACK_SECRET_ARN = module.rota_channel_notifier_slack.secret_arn
    SLACK_CHANNEL_ID = local.rota_channel_notifier_slack_channels[
      local.environment_shorthand
    ]
  }
}

# ------------------------------------------------------------------------------
# Auto email ears/sars
# ------------------------------------------------------------------------------

module "send_ear_sar_response" {
  count                          = local.is-test ? 0 : 1
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "send_ear_sar_response"
  role_name                      = aws_iam_role.send_ear_sar_response[0].name
  role_arn                       = aws_iam_role.send_ear_sar_response[0].arn
  handler                        = "send_ear_sar_response.handler"
  memory_size                    = 512
  timeout                        = 60
  reserved_concurrent_executions = 1

  production_dev = local.is-production ? "prod" : (
    local.is-preproduction ? "preprod" : (
      local.is-test ? "test" : "dev"
    )
  )
  core_shared_services_id = local.environment_management.account_ids[
    "core-shared-services-production"
  ]

  security_group_ids = [
    aws_security_group.lambda_gov_notify_access.id,
  ]

  subnet_ids = data.aws_subnets.shared-private.ids

  environment_variables = {
    GOV_NOTIFY_API_KEY          = jsondecode(data.aws_secretsmanager_secret_version.gov_notify_details[0].secret_string)["api_key"]
    GOV_NOTIFY_EAR_SAR_TEMPLATE = jsondecode(data.aws_secretsmanager_secret_version.gov_notify_details[0].secret_string)["ear_sar_template"]
    EAR_SAR_REPLY_EMAILS        = jsondecode(data.aws_secretsmanager_secret_version.gov_notify_details[0].secret_string)["emails"]
    GOV_NOTIFY_REPLY_KEY        = jsondecode(data.aws_secretsmanager_secret_version.gov_notify_details[0].secret_string)["reply_key"]
  }
}

#-----------------------------------------------------------------------------------
# Trigger DLT Iceberg Maintenance
#-----------------------------------------------------------------------------------

module "trigger_dlt_iceberg_maintenance" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "trigger_dlt_iceberg_maintenance"
  image_name                     = "trigger_dlt_iceberg_maintenance"
  role_name                      = aws_iam_role.trigger_dlt_iceberg_maintenance.name
  role_arn                       = aws_iam_role.trigger_dlt_iceberg_maintenance.arn
  memory_size                    = 2048
  timeout                        = 60
  reserved_concurrent_executions = 1
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.env_name
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids

  environment_variables = {
    CATALOG_ID              = data.aws_caller_identity.current.account_id
    ENVIRONMENT_NAME        = local.env_name
    ATHENA_WORKGROUP        = aws_athena_workgroup.dlt_iceberg_maintenance.name
    MOD_PLAT_ACCOUNT_ALIAS  = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER = local.env_account_id
  }

  depends_on = [
    aws_iam_role_policy.trigger_dlt_iceberg_maintenance,
    aws_lakeformation_permissions.dlt_iceberg_maintenance_database_access,
    aws_lakeformation_permissions.dlt_iceberg_maintenance_table_access,
    aws_lakeformation_permissions.dlt_iceberg_maintenance_data_location,
  ]
}

module "poll_dlt_iceberg_maintenance" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "poll_dlt_iceberg_maintenance"
  image_name                     = "poll_dlt_iceberg_maintenance"
  role_name                      = aws_iam_role.poll_dlt_iceberg_maintenance.name
  role_arn                       = aws_iam_role.poll_dlt_iceberg_maintenance.arn
  memory_size                    = 1024
  timeout                        = 60
  reserved_concurrent_executions = 1
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.env_name
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids

  environment_variables = {
    CATALOG_ID              = data.aws_caller_identity.current.account_id
    ENVIRONMENT_NAME        = local.env_name
    ATHENA_WORKGROUP        = aws_athena_workgroup.dlt_iceberg_maintenance.name
    MAX_WAIT_SECONDS        = "2700"
    MOD_PLAT_ACCOUNT_ALIAS  = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER = local.env_account_id
  }

  depends_on = [aws_iam_role_policy.poll_dlt_iceberg_maintenance]
}

module "register_athena" {
  count                          = 1
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "register_athena"
  image_name                     = "register_athena"
  role_name                      = aws_iam_role.register_athena[0].name
  role_arn                       = aws_iam_role.register_athena[0].arn
  memory_size                    = 1024
  timeout                        = 60
  reserved_concurrent_executions = 2
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.env_name
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids

  environment_variables = {
    ENVIRONMENT_NAME     = local.env_name
    RAW_FORMATTED_BUCKET = "s3://${module.s3-raw-formatted-data-bucket.bucket.id}"
  }

  depends_on = [
    aws_iam_role_policy_attachment.register_athena,
    aws_lakeformation_permissions.api_int_db_level_perms,
    aws_lakeformation_permissions.api_int_table_level_perms,
  ]
}

module "trigger_cadt_daily_run" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "trigger_cadt_daily_run"
  image_name                     = "trigger_cadt_daily_run"
  role_name                      = module.trigger_cadt_daily_run_iam_role.name
  role_arn                       = module.trigger_cadt_daily_run_iam_role.arn
  memory_size                    = 1024
  timeout                        = 60
  reserved_concurrent_executions = 2
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.env_name
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids

  environment_variables = {
    TRIGGER_CADT_URL = "https://${module.trigger_cadt_api.api_gateway_id}.execute-api.${data.aws_region.current.name}.amazonaws.com/request/execute"
  }
}

# ------------------------------------------
# count_daily_files
# ------------------------------------------

module "count_daily_files" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "count_daily_files"
  image_name                     = "count_daily_files"
  role_name                      = module.count_daily_files_iam_role.name
  role_arn                       = module.count_daily_files_iam_role.arn
  memory_size                    = 1024
  timeout                        = 60
  reserved_concurrent_executions = 2
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.env_name
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids

  environment_variables = {
    MOD_PLAT_ACCOUNT_ALIAS       = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER      = local.env_account_id
    POWERTOOLS_METRICS_NAMESPACE = "EMD/raw-against-data"
    METRIC_NAMESPACE             = local.count_daily_files_metric_namespace
  }
}

# ------------------------------------------
# send_data_quality_tables_to_serco
# ------------------------------------------

module "send_data_quality_tables_to_serco" {
  source                         = "./modules/lambdas"
  is_image                       = true
  function_name                  = "send_data_quality_tables_to_serco"
  image_name                     = "send_data_quality_tables_to_serco"
  role_name                      = module.send_data_quality_tables_to_serco_iam_role.name
  role_arn                       = module.send_data_quality_tables_to_serco_iam_role.arn
  memory_size                    = 1024
  timeout                        = 60
  reserved_concurrent_executions = 2
  core_shared_services_id        = local.environment_management.account_ids["core-shared-services-production"]
  production_dev                 = local.env_name
  security_group_ids             = [aws_security_group.lambda_generic.id]
  subnet_ids                     = data.aws_subnets.shared-private.ids

  environment_variables = {
    MOD_PLAT_ACCOUNT_ALIAS     = terraform.workspace
    MOD_PLAT_ACCOUNT_NUMBER    = local.env_account_id
    GOV_NOTIFY_API_KEY         = jsondecode(data.aws_secretsmanager_secret_version.send_data_quality_tables_to_serco.secret_string)["api_key"]
    GOV_NOTIFY_DQ_TEMPLATE     = jsondecode(data.aws_secretsmanager_secret_version.send_data_quality_tables_to_serco.secret_string)["template"]
    SERCO_DATA_QUALITY_EMAIL   = jsondecode(data.aws_secretsmanager_secret_version.send_data_quality_tables_to_serco.secret_string)["email"]
    GOV_NOTIFY_REPLY_KEY       = jsondecode(data.aws_secretsmanager_secret_version.send_data_quality_tables_to_serco.secret_string)["reply_key"]
    SECRET_AZURE_TENANT_ID     = jsondecode(data.aws_secretsmanager_secret_version.entra_app_details[0].secret_string)["tenant_id"]
    SECRET_AZURE_CLIENT_ID     = jsondecode(data.aws_secretsmanager_secret_version.entra_app_details[0].secret_string)["client_id"]
    SECRET_AZURE_CLIENT_SECRET = jsondecode(data.aws_secretsmanager_secret_version.entra_app_details[0].secret_string)["client_secret"]
  }
}
