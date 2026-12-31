locals {
  cross_account_map           = local.is-test ? "development" : local.is-production ? "preproduction" : null
  cross_account_map_shorthand = local.is-test ? "dev" : local.is-production ? "preprod" : null
  cross_account_bucket        = local.is-test || local.is-production ? "arn:aws:s3:::emds-${local.cross_account_map_shorthand}-land-*/*" : ""
  cross_account_kms           = local.is-test || local.is-production ? "arn:aws:kms:${data.aws_region.current.name}:${local.environment_management.account_ids["electronic-monitoring-data-${local.cross_account_map}"]}:key/*" : ""
  ears_sars_athena_dbs = [
    "sar_ear_reports_mart${local.dbt_suffix}",
    "emd_historic_int${local.dbt_suffix}",
    "am_stg${local.dbt_suffix}",
    "intermediate_tasking${local.dbt_suffix}"
  ]

  load_lambda_databases = [
    "staged_mdss${local.dbt_suffix}",
    "acquisitive_crime${local.dbt_suffix}",
    "allied_mdss${local.db_suffix}",
    "data_insights${local.dbt_suffix}"
  ]

  dlt_iceberg_maintenance_databases = [
    "allied_mdss${local.db_suffix}",
    "serco_fms${local.db_suffix}",
    "allied_gems${local.db_suffix}"
  ]

  dlt_iceberg_maintenance_table_prefixes = toset([
    for database in local.dlt_iceberg_maintenance_databases :
    "staging/${database}_pipeline/${database}/_dlt_loads"
  ])

}

# ------------------------------------------
# output_file_structure_as_json_from_zip
# ------------------------------------------

resource "aws_iam_role" "extract_metadata_from_atrium_unstructured" {
  name               = "extract_metadata_from_atrium_unstructured"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "extract_metadata_from_atrium_unstructured_s3_policy_document" {
  statement {
    sid    = "S3PermissionsForZipFileRetrieval"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
      "s3:GetObject",
      "s3:GetBucketLocation"
    ]
    resources = [
      "${module.s3-data-bucket.bucket.arn}/*",
      module.s3-data-bucket.bucket.arn
    ]
  }
  statement {
    sid    = "S3PermissionsForPlacingJsonInAnotherBucket"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
      "s3:PutObject",
      "s3:GetBucketLocation"
    ]
    resources = [
      "${module.s3-json-directory-structure-bucket.bucket.arn}/*",
      module.s3-json-directory-structure-bucket.bucket.arn
    ]
  }
}

resource "aws_iam_policy" "extract_metadata_from_atrium_unstructured_s3_policy" {
  name        = "extract-metadata-from-atrium-unstructured-lambda-s3-policy"
  description = "Policy for Lambda to use S3 for extract_metadata_from_atrium_unstructured"
  policy      = data.aws_iam_policy_document.extract_metadata_from_atrium_unstructured_s3_policy_document.json
}

resource "aws_iam_role_policy_attachment" "extract_metadata_from_atrium_unstructured_s3_policy_attachment" {
  role       = aws_iam_role.extract_metadata_from_atrium_unstructured.name
  policy_arn = aws_iam_policy.extract_metadata_from_atrium_unstructured_s3_policy.arn
}

resource "aws_lambda_permission" "s3_allow_output_file_structure_as_json_from_zip" {
  statement_id  = "AllowOutputFileStructureAsJsonFromZipExecutionFromS3Bucket"
  action        = "lambda:InvokeFunction"
  function_name = module.output_file_structure_as_json_from_zip.lambda_function_arn
  principal     = "s3.amazonaws.com"
  source_arn    = module.s3-data-bucket.bucket.arn
}


# ------------------------------------------
# load table from json to athena
# ------------------------------------------

resource "aws_iam_role" "load_json_table" {
  name               = "load_json_table"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "load_json_table_s3_policy_document" {
  statement {
    sid    = "S3PermissionsForLoadingJsonTable"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:DeleteObject",
      "s3:GetObjectAttributes",
      "s3:ListBucket",
      "s3:GetBucketLocation"
    ]
    resources = [
      "${module.s3-json-directory-structure-bucket.bucket.arn}/*",
      module.s3-json-directory-structure-bucket.bucket.arn,
      "${module.s3-athena-bucket.bucket.arn}/*",
      module.s3-athena-bucket.bucket.arn,
      module.s3-metadata-bucket.bucket.arn,
      "${module.s3-metadata-bucket.bucket.arn}/*",
    ]
  }
  statement {
    sid    = "AthenaPermissionsForLoadingJsonTable"
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:StopQueryExecution"
    ]
    resources = [
      "arn:aws:athena:${data.aws_region.current.region}:${local.env_account_id}:*/*"
    ]
  }
  statement {
    sid    = "GluePermissionsForLoadingJsonTable"
    effect = "Allow"
    actions = [
      "glue:GetTable",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:CreateTable",
      "glue:DeleteTable",
      "glue:CreateDatabase",
      "glue:DeleteDatabase",
      "glue:UpdateTable"
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${local.env_account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${local.env_account_id}:schema/*",
      "arn:aws:glue:${data.aws_region.current.region}:${local.env_account_id}:table/*/*",
      "arn:aws:glue:${data.aws_region.current.region}:${local.env_account_id}:database/*"
    ]
  }
  statement {
    sid    = "SecretGetSlackKey"
    effect = "Allow"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:ListSecrets",
      "secretsmanager:ListSecretVersionIds"
    ]
    resources = ["arn:aws:secretsmanager:eu-west-2:${data.aws_caller_identity.current.account_id}:secret:dlt-slack-test/*"]
  }
}

resource "aws_iam_policy" "load_json_table" {
  name        = "load-json-table-s3-policy"
  description = "Policy for Lambda to use S3 for lambda"
  policy      = data.aws_iam_policy_document.load_json_table_s3_policy_document.json
}

resource "aws_iam_role_policy_attachment" "load_json_table_s3_policy_policy_attachment" {
  role       = aws_iam_role.load_json_table.name
  policy_arn = aws_iam_policy.load_json_table.arn
}

# ------------------------------------------
# unzip file
# ------------------------------------------

resource "aws_iam_role" "unzip_single_file" {
  name               = "unzip_single_file"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "place_unzipped_file_s3_policy_document" {
  statement {
    sid    = "S3PermissionsForDumpingUnzippedFile"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
      "s3:GetBucketLocation"
    ]
    resources = [
      "${module.s3-ears-sars-bucket.bucket.arn}/*",
      module.s3-ears-sars-bucket.bucket.arn,
    ]
  }
}

data "aws_iam_policy_document" "get_zip_file_s3_policy_document" {
  statement {
    sid    = "S3PermissionsForGettingZipFile"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectAttributes",
    ]
    resources = [
      "${module.s3-data-bucket.bucket.arn}/*.zip",
    ]
  }
}

data "aws_iam_policy_document" "list_data_store_bucket_s3_policy_document" {
  statement {
    sid    = "S3PermissionsForListingDataStore"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
      "s3:GetBucketLocation",
    ]
    resources = [
      module.s3-data-bucket.bucket.arn,
    ]
  }
}

resource "aws_iam_policy" "get_zip_file_s3" {
  name        = "get-zip-file-s3-policy"
  description = "Policy for Lambda to get zip file from S3"
  policy      = data.aws_iam_policy_document.get_zip_file_s3_policy_document.json
}

resource "aws_iam_role_policy_attachment" "get_zip_file_s3_policy_policy_attachment" {
  role       = aws_iam_role.unzip_single_file.name
  policy_arn = aws_iam_policy.get_zip_file_s3.arn
}

resource "aws_iam_policy" "list_data_store_bucket" {
  name        = "list-data-store-bucket-policy"
  description = "Policy for Lambda to list the data store S3 bucket"
  policy      = data.aws_iam_policy_document.list_data_store_bucket_s3_policy_document.json
}

resource "aws_iam_role_policy_attachment" "list_data_store_bucket_policy_policy_attachment" {
  role       = aws_iam_role.unzip_single_file.name
  policy_arn = aws_iam_policy.list_data_store_bucket.arn
}


resource "aws_iam_policy" "place_unzip_single_file" {
  name        = "place-unzip-single-file-s3-policy"
  description = "Policy for Lambda to use S3 for lambda"
  policy      = data.aws_iam_policy_document.place_unzipped_file_s3_policy_document.json
}

resource "aws_iam_role_policy_attachment" "place_unzip_single_file_s3_policy_policy_attachment" {
  role       = aws_iam_role.unzip_single_file.name
  policy_arn = aws_iam_policy.place_unzip_single_file.arn
}

# ----------------------------
# unzipped_presigned_url
# ----------------------------

resource "aws_iam_role" "unzipped_presigned_url" {
  name               = "unzipped_presigned_url"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "get_unzipped_presigned_url_file_s3_policy_document" {
  statement {
    sid    = "S3PermissionsForDumpingUnzippedFile"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject"
    ]
    resources = [
      "${module.s3-ears-sars-bucket.bucket.arn}/*",
      module.s3-ears-sars-bucket.bucket.arn,
    ]
  }
}


resource "aws_iam_policy" "unzipped_presigned_url_s3" {
  name        = "unzipped-presigned-url-s3-policy"
  description = "Policy for Lambda to create presigned url for unzipped file from S3"
  policy      = data.aws_iam_policy_document.get_unzipped_presigned_url_file_s3_policy_document.json
}

resource "aws_iam_role_policy_attachment" "unzipped_presigned_url_s3_policy_policy_attachment" {
  role       = aws_iam_role.unzipped_presigned_url.name
  policy_arn = aws_iam_policy.unzipped_presigned_url_s3.arn
}

#-----------------------------------------------------------------------------------
# Rotate IAM keys
#-----------------------------------------------------------------------------------

resource "aws_iam_role" "rotate_iam_keys" {
  name               = "rotate-iam-keys-lambda-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

#-----------------------------------------------------------------------------------
# Virus scanning - definition upload
#-----------------------------------------------------------------------------------

resource "aws_iam_role" "virus_scan_definition_upload" {
  name               = "virus_scan_definition_upload"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "virus_scan_definition_upload_policy_document" {
  statement {
    sid    = "AllowS3"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject"
    ]
    resources = ["${module.s3-clamav-definitions-bucket.bucket.arn}/*"]
  }
}

resource "aws_iam_policy" "virus_scan_definition_upload" {
  name        = "virus-scan-definitions-upload-policy"
  description = "Policy for Lambda to get and upload latest clamav virus definitions"
  policy      = data.aws_iam_policy_document.virus_scan_definition_upload_policy_document.json
}

resource "aws_iam_role_policy_attachment" "virus_scan_definition_upload_policy_attachment" {
  role       = aws_iam_role.virus_scan_definition_upload.name
  policy_arn = aws_iam_policy.virus_scan_definition_upload.arn
}

#-----------------------------------------------------------------------------------
# Virus scanning - file scanning
#-----------------------------------------------------------------------------------

resource "aws_iam_role" "virus_scan_file" {
  name               = "virus_scan_file"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "virus_scan_file_policy_document" {
  statement {
    sid    = "S3PermissionsForScanDefinitionsBucket"
    effect = "Allow"
    actions = [
      "s3:GetObject",
    ]
    resources = ["${module.s3-clamav-definitions-bucket.bucket.arn}/*"]
  }
  statement {
    sid    = "S3PermissionsForReceivedBucket"
    effect = "Allow"
    actions = [
      "s3:CopyObject",
      "s3:DeleteObject",
      "s3:GetObject",
      "s3:GetObjectTagging",
    ]
    resources = ["${module.s3-received-files-bucket.bucket.arn}/*"]
  }
  statement {
    sid    = "S3PermissionsForQuarantineAndProcessedBucket"
    effect = "Allow"
    actions = [
      "s3:CopyObject",
      "s3:PutObject",
      "s3:GetObjectTagging",
      "s3:PutObjectTagging",
    ]
    resources = [
      "${module.s3-quarantine-files-bucket.bucket.arn}/*",
      "${module.s3-data-bucket.bucket.arn}/*",
    ]
  }
}

resource "aws_iam_policy" "virus_scan_file" {
  name        = "virus-scan-file-policy"
  description = "Policy for Lambda to virus scan and move files"
  policy      = data.aws_iam_policy_document.virus_scan_file_policy_document.json
}

resource "aws_iam_role_policy_attachment" "virus_scan_file_policy_attachment" {
  role       = aws_iam_role.virus_scan_file.name
  policy_arn = aws_iam_policy.virus_scan_file.arn
}

#-----------------------------------------------------------------------------------
# Load FMS JSON data
#-----------------------------------------------------------------------------------

resource "aws_iam_role" "format_json_fms_data" {
  name               = "format_json_fms_data"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "format_json_fms_data_policy_document" {
  statement {
    sid    = "S3PermissionsForGetUnformattedJSONFiles"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectTagging",
      "s3:PutObject",
      "s3:PutObjectTagging",
    ]
    resources = ["${module.s3-data-bucket.bucket.arn}/*"]
  }
  statement {
    sid    = "S3PermissionsForPutFormattedJSONFiles"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:PutObjectTagging",
    ]
    resources = [
      "${module.s3-raw-formatted-data-bucket.bucket.arn}/*",
    ]
  }
}

resource "aws_iam_policy" "format_json_fms_data" {
  name        = "format-json-fms-data"
  description = "Policy for lambda to format FMS data from data to raw-formatted bucket"
  policy      = data.aws_iam_policy_document.format_json_fms_data_policy_document.json
}

resource "aws_iam_role_policy_attachment" "format_json_fms_data_policy_attachment" {
  role       = aws_iam_role.format_json_fms_data.name
  policy_arn = aws_iam_policy.format_json_fms_data.arn
}

#-----------------------------------------------------------------------------------
# Load MDSS JSON data
#-----------------------------------------------------------------------------------

resource "aws_iam_role" "copy_mdss_data" {
  name               = "copy_mdss_data"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "copy_mdss_data_policy_document" {
  statement {
    sid    = "S3PermissionsForGetJSONLFiles"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectTagging",
      "s3:PutObject",
      "s3:PutObjectTagging",
    ]
    resources = ["${module.s3-data-bucket.bucket.arn}/*"]
  }
  statement {
    sid    = "S3PermissionsForPutJSONLFiles"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:PutObjectTagging",
    ]
    resources = [
      "${module.s3-raw-formatted-data-bucket.bucket.arn}/*",
    ]
  }
}

resource "aws_iam_policy" "copy_mdss_data" {
  name        = "copy-mdss-data"
  description = "Policy for copying MDSS data from data to raw-formatted bucket"
  policy      = data.aws_iam_policy_document.copy_mdss_data_policy_document.json
}

resource "aws_iam_role_policy_attachment" "copy_mdss_data_policy_attachment" {
  role       = aws_iam_role.copy_mdss_data.name
  policy_arn = aws_iam_policy.copy_mdss_data.arn
}

#-----------------------------------------------------------------------------------
# Calculate Checksum Algorithim
#-----------------------------------------------------------------------------------


resource "aws_iam_role" "calculate_checksum" {
  name               = "calculate-checksum-lambda-iam-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "calculate_checksum" {
  statement {
    sid    = "S3ObjectPermissions"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:PutObjectTagging",
      "s3:PutObjectAcl",
      "s3:GetObject",
      "s3:GetObjectVersion",
      "s3:GetObjectTagging",
      "s3:GetObjectAttributes",
      "s3:GetObjectVersionAttributes",
    ]
    resources = ["${module.s3-data-bucket.bucket.arn}/*"]
  }
  statement {
    sid    = "S3BucketPermissions"
    effect = "Allow"
    actions = [
      "s3:ListBucket"
    ]
    resources = [module.s3-data-bucket.bucket.arn]
  }
}

resource "aws_iam_role_policy" "calculate_checksum" {
  name   = "calculate_checksum-lambda-iam-policy"
  role   = aws_iam_role.calculate_checksum.id
  policy = data.aws_iam_policy_document.calculate_checksum.json
}


#-----------------------------------------------------------------------------------
# Process FMS metadata IAM Role
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "process_fms_metadata_lambda_role_policy_document" {
  statement {
    sid    = "S3Permissions"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetBucketLocation",
      "s3:ListBucket",
      "s3:PutObject",
    ]
    resources = [
      "${module.s3-data-bucket.bucket.arn}/*",
      module.s3-data-bucket.bucket.arn,
    ]
  }
  statement {
    sid    = "SQSQueuePermissions"
    effect = "Allow"
    actions = [
      "sqs:SendMessage"
    ]
    resources = [
      aws_sqs_queue.format_fms_json_event_queue.arn
    ]
  }
  statement {
    sid    = "AllowPublishToAlertsTopic"
    effect = "Allow"
    actions = [
      "sns:Publish",
    ]
    resources = [aws_sns_topic.emds_alerts.arn]
  }
  statement {
    sid    = "AllowLambdaToUseKey"
    effect = "Allow"
    actions = [
      "kms:GenerateDataKey",
      "kms:Decrypt"
    ]
    resources = ["*"]
  }
}


resource "aws_iam_role" "process_fms_metadata" {
  name               = "process_fms_metadata_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "process_fms_metadata_lambda_role_policy" {
  name   = "process_fms_metadata_lambda_policy"
  policy = data.aws_iam_policy_document.process_fms_metadata_lambda_role_policy_document.json
}

resource "aws_iam_role_policy_attachment" "process_fms_metadata_lambda_policy_attachment" {
  role       = aws_iam_role.process_fms_metadata.name
  policy_arn = aws_iam_policy.process_fms_metadata_lambda_role_policy.arn
}



#-----------------------------------------------------------------------------------
# Load DMS Data IAM Role
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "load_dms_output_lambda_role_policy_document" {
  statement {
    sid    = "S3Permissions"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObjectAttributes",
      "s3:GetObject",
      "s3:DeleteObject",
    ]
    resources = [
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/staging/*",
      "${module.s3-athena-bucket.bucket.arn}/output/*",
    ]
  }
  statement {
    sid    = "S3GetPermissions"
    effect = "Allow"
    actions = [
      "s3:GetObjectAttributes",
      "s3:GetObject",
    ]
    resources = [
      "${module.s3-dms-target-store-bucket.bucket.arn}/*"
    ]
  }
  statement {
    sid    = "S3ListingPermissions"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      module.s3-create-a-derived-table-bucket.bucket.arn
    ]
  }
  statement {
    sid    = "AthenaPermissionsForLoadData"
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:StopQueryExecution"
    ]
    resources = [
      "arn:aws:athena:${data.aws_region.current.region}:${data.aws_caller_identity.current.id}:workgroup/${data.aws_caller_identity.current.id}-default",
    ]
  }
  statement {
    sid    = "GluePermissionsForLoad"
    effect = "Allow"
    actions = [
      "glue:GetTable",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:CreateTable",
      "glue:DeleteTable",
      "glue:CreateDatabase",
      "glue:DeleteDatabase",
      "glue:UpdateTable",
      "glue:GetPartition",
      "glue:GetPartitions",
      "glue:GetCatalog"
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/*/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userDefinedFunction/*/*",
    ]
  }
  statement {
    sid    = "GetDataAccessAndTagsForLakeFormation"
    effect = "Allow"
    actions = [
      "lakeformation:GetDataAccess",
      "lakeformation:GetResourceLFTags",
    ]
    resources = ["*"]
  }
  statement {
    sid       = "ListAccountAlias"
    effect    = "Allow"
    actions   = ["iam:ListAccountAliases"]
    resources = ["*"]
  }
  statement {
    sid       = "ListAllBucket"
    effect    = "Allow"
    actions   = ["s3:ListAllMyBuckets", "s3:GetBucketLocation"]
    resources = ["*"]
  }
}

resource "aws_iam_role" "load_dms_output" {
  name               = "load_dms_output_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "load_dms_output_lambda_role_policy" {
  name   = "load_dms_output_lambda_policy"
  policy = data.aws_iam_policy_document.load_dms_output_lambda_role_policy_document.json
}

resource "aws_iam_role_policy_attachment" "load_dms_output_lambda_policy_attachment" {
  role       = aws_iam_role.load_dms_output.name
  policy_arn = aws_iam_policy.load_dms_output_lambda_role_policy.arn
}

module "share_dbs_with_dms_lambda_role" {
  source                   = "./modules/lakeformation_database_share"
  dbs_to_grant             = toset(local.historic_source_dbs)
  data_bucket_lf_resources = toset([aws_lakeformation_resource.data_bucket.arn])
  role_arn                 = aws_iam_role.load_dms_output.arn
  db_exists                = true
  de_role_arn              = null
}

resource "aws_lakeformation_permissions" "dms_add_create_db" {
  count            = local.is-development ? 0 : 1
  permissions      = ["CREATE_DATABASE", "DROP"]
  principal        = aws_iam_role.load_dms_output.arn
  catalog_resource = true
}


#-----------------------------------------------------------------------------------
# Load MDSS Data IAM Role
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "load_mdss_lambda_role_policy_document" {
  statement {
    sid    = "S3Permissions"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObjectAttributes",
      "s3:GetObject",
      "s3:DeleteObject",
      "s3:DeleteObjects",
    ]
    resources = [
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/staging/allied_mdss${local.db_suffix}_pipeline/*",
      "${module.s3-athena-bucket.bucket.arn}/output/*",
      "${module.s3-athena-bucket.bucket.arn}/*",
    ]
  }

  statement {
    sid    = "S3GetPermissions"
    effect = "Allow"
    actions = [
      "s3:GetObjectAttributes",
      "s3:GetObject",
    ]
    resources = [
      "${module.s3-raw-formatted-data-bucket.bucket.arn}/allied/mdss/*"
    ]
  }

  statement {
    sid    = "S3ListingPermissions"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      module.s3-create-a-derived-table-bucket.bucket.arn
    ]
  }

  statement {
    sid    = "AthenaPermissionsForLoadData"
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:StopQueryExecution"
    ]
    resources = [
      "arn:aws:athena:${data.aws_region.current.region}:${data.aws_caller_identity.current.id}:workgroup/${data.aws_caller_identity.current.id}-default",
    ]
  }

  statement {
    sid    = "GluePermissionsForLoad"
    effect = "Allow"
    actions = [
      "glue:GetTable",
      "glue:GetTables",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:CreateTable",
      "glue:DeleteTable",
      "glue:CreateDatabase",
      "glue:DeleteDatabase",
      "glue:UpdateTable",
      "glue:GetPartition",
      "glue:GetPartitions",
      "glue:GetCatalog"
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/*/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userDefinedFunction/*/*",
    ]
  }

  statement {
    sid    = "GetDataAccessAndTagsForLakeFormation"
    effect = "Allow"
    actions = [
      "lakeformation:GetDataAccess",
      "lakeformation:GetResourceLFTags",
    ]
    resources = ["*"]
  }

  statement {
    sid       = "ListAccountAlias"
    effect    = "Allow"
    actions   = ["iam:ListAccountAliases"]
    resources = ["*"]
  }

  statement {
    sid       = "ListAllBucket"
    effect    = "Allow"
    actions   = ["s3:ListAllMyBuckets", "s3:GetBucketLocation"]
    resources = ["*"]
  }

  statement {
    sid    = "AllowCleanupQueueAccess"
    effect = "Allow"
    actions = [
      "sqs:SendMessage",
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:GetQueueUrl",
    ]
    resources = [aws_sqs_queue.clean_dlt_load_queue.arn]
  }

  statement {
    sid    = "S3ManifestMarkers"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
    ]
    resources = [
      "${module.s3-metadata-bucket.bucket.arn}/mdss-manifest/*",
    ]
  }
  statement {
    sid    = "AllowUseOfMetadataBucketKmsKey"
    effect = "Allow"
    actions = [
      "kms:GenerateDataKey",
      "kms:Decrypt",
    ]
    resources = [
      module.kms_metadata_key.key_arn,
    ]
  }
}

resource "aws_iam_role" "load_mdss" {
  name               = "load_mdss_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "load_mdss_lambda_role_policy" {
  name   = "load_mdss_lambda_policy"
  policy = data.aws_iam_policy_document.load_mdss_lambda_role_policy_document.json
}

resource "aws_iam_role_policy_attachment" "load_mdss_output_lambda_policy_attachment" {
  role       = aws_iam_role.load_mdss.name
  policy_arn = aws_iam_policy.load_mdss_lambda_role_policy.arn
}

module "share_db_with_mdss_lambda_role" {
  source                   = "./modules/lakeformation_database_share"
  dbs_to_grant             = toset(["allied_mdss${local.db_suffix}"])
  data_bucket_lf_resources = toset([aws_lakeformation_resource.data_bucket.arn])
  role_arn                 = aws_iam_role.load_mdss.arn
  db_exists                = !local.is-development
  de_role_arn              = local.is-development ? try(one(data.aws_iam_roles.mod_plat_roles.arns)) : null
}

resource "aws_lakeformation_permissions" "add_create_db" {
  permissions      = ["CREATE_DATABASE", "DROP"]
  principal        = aws_iam_role.load_mdss.arn
  catalog_resource = true
}

#-----------------------------------------------------------------------------------
# Load GEMS Data IAM Role
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "load_gems_lambda_role_policy_document" {
  statement {
    sid    = "S3Permissions"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObjectAttributes",
      "s3:GetObject",
      "s3:DeleteObject",
    ]
    resources = [
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/staging/allied_gems${local.db_suffix}_pipeline/*",
      "${module.s3-athena-bucket.bucket.arn}/output/*",
      "${module.s3-athena-bucket.bucket.arn}/*",
      "${module.s3-raw-formatted-data-bucket.bucket.arn}/allied/gems/validation_rejected/*",
      "${module.s3-metadata-bucket.bucket.arn}/schemas/allied/gems*",

    ]
  }
  statement {
    sid    = "S3ManifestMarkers"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
    ]
    resources = [
      "${module.s3-metadata-bucket.bucket.arn}/gems-manifest/*",
    ]
  }
  statement {
    sid    = "S3GetPermissions"
    effect = "Allow"
    actions = [
      "s3:GetObjectAttributes",
      "s3:GetObject",
      "s3:GetObjectTagging",
      "s3:PutObject",
      "s3:PutObjectTagging",
    ]
    resources = [
      "${module.s3-raw-formatted-data-bucket.bucket.arn}/allied/gems*"
    ]
  }
  statement {
    sid    = "S3ListingPermissions"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      module.s3-raw-formatted-data-bucket.bucket.arn,
      module.s3-create-a-derived-table-bucket.bucket.arn,
      module.s3-metadata-bucket.bucket.arn
    ]
  }
  statement {
    sid    = "AthenaPermissionsForLoadData"
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:StopQueryExecution"
    ]
    resources = [
      "arn:aws:athena:${data.aws_region.current.region}:${data.aws_caller_identity.current.id}:workgroup/${data.aws_caller_identity.current.id}-default",
    ]
  }
  statement {
    sid    = "GluePermissionsForLoad"
    effect = "Allow"
    actions = [
      "glue:GetTable",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:CreateTable",
      "glue:DeleteTable",
      "glue:CreateDatabase",
      "glue:DeleteDatabase",
      "glue:UpdateTable",
      "glue:GetPartition",
      "glue:GetPartitions",
      "glue:GetCatalog"
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/*/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userDefinedFunction/*/*",
    ]
  }
  statement {
    sid    = "GetDataAccessAndTagsForLakeFormation"
    effect = "Allow"
    actions = [
      "lakeformation:GetDataAccess",
      "lakeformation:GetResourceLFTags",
    ]
    resources = ["*"]
  }
  statement {
    sid       = "ListAccountAlias"
    effect    = "Allow"
    actions   = ["iam:ListAccountAliases"]
    resources = ["*"]
  }
  statement {
    sid       = "ListAllBucket"
    effect    = "Allow"
    actions   = ["s3:ListAllMyBuckets", "s3:GetBucketLocation"]
    resources = ["*"]
  }
  statement {
    sid    = "AllowCleanupQueueAccess"
    effect = "Allow"
    actions = [
      "sqs:SendMessage",
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:GetQueueUrl",
    ]
    resources = [aws_sqs_queue.clean_dlt_load_queue.arn]
  }
  statement {
    sid    = "AllowPublishToAlertsTopic"
    effect = "Allow"
    actions = [
      "sns:Publish",
    ]
    resources = [aws_sns_topic.emds_alerts.arn]
  }
  statement {
    sid    = "AllowLambdaToUseKey"
    effect = "Allow"
    actions = [
      "kms:GenerateDataKey",
      "kms:Decrypt"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role" "load_gems" {
  name               = "load_gems_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "load_gems_lambda_role_policy" {
  name   = "load_gems_lambda_policy"
  policy = data.aws_iam_policy_document.load_gems_lambda_role_policy_document.json
}

resource "aws_iam_role_policy_attachment" "load_gems_output_lambda_policy_attachment" {
  role       = aws_iam_role.load_gems.name
  policy_arn = aws_iam_policy.load_gems_lambda_role_policy.arn
}

module "share_db_with_gems_lambda_role" {
  source                   = "./modules/lakeformation_database_share"
  dbs_to_grant             = toset(["allied_gems${local.db_suffix}"])
  data_bucket_lf_resources = toset([aws_lakeformation_resource.data_bucket.arn])
  role_arn                 = aws_iam_role.load_gems.arn
  de_role_arn              = try(one(data.aws_iam_roles.mod_plat_roles.arns))
}

resource "aws_lakeformation_permissions" "gems_add_create_db" {
  permissions      = ["CREATE_DATABASE", "DROP"]
  principal        = aws_iam_role.load_gems.arn
  catalog_resource = true
}

#-----------------------------------------------------------------------------------
# Load FMS Data IAM Role
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "load_fms_lambda_role_policy_document" {
  statement {
    sid    = "S3Permissions"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObjectAttributes",
      "s3:GetObject",
      "s3:DeleteObject",
    ]
    resources = [
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/staging/serco_fms${local.db_suffix}_pipeline/*",
      "${module.s3-athena-bucket.bucket.arn}/output/*",
      "${module.s3-athena-bucket.bucket.arn}/*",
      "${module.s3-raw-formatted-data-bucket.bucket.arn}/serco/fms/validation_rejected/*",
      "${module.s3-metadata-bucket.bucket.arn}/schemas/serco/fms/*",

    ]
  }
  statement {
    sid    = "S3GetPermissions"
    effect = "Allow"
    actions = [
      "s3:GetObjectAttributes",
      "s3:GetObject",
      "s3:GetObjectTagging",
      "s3:PutObject",
      "s3:PutObjectTagging",
    ]
    resources = [
      "${module.s3-raw-formatted-data-bucket.bucket.arn}/serco/fms/*"
    ]
  }
  statement {
    sid    = "S3ListingPermissions"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      module.s3-raw-formatted-data-bucket.bucket.arn,
      module.s3-create-a-derived-table-bucket.bucket.arn,
      module.s3-metadata-bucket.bucket.arn
    ]
  }
  statement {
    sid    = "AthenaPermissionsForLoadData"
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:StopQueryExecution"
    ]
    resources = [
      "arn:aws:athena:${data.aws_region.current.region}:${data.aws_caller_identity.current.id}:workgroup/${data.aws_caller_identity.current.id}-default",
    ]
  }
  statement {
    sid    = "GluePermissionsForLoad"
    effect = "Allow"
    actions = [
      "glue:GetTable",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:CreateTable",
      "glue:DeleteTable",
      "glue:CreateDatabase",
      "glue:DeleteDatabase",
      "glue:UpdateTable",
      "glue:GetPartition",
      "glue:GetPartitions",
      "glue:GetCatalog"
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/*/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userDefinedFunction/*/*",
    ]
  }
  statement {
    sid    = "GetDataAccessAndTagsForLakeFormation"
    effect = "Allow"
    actions = [
      "lakeformation:GetDataAccess",
      "lakeformation:GetResourceLFTags",
    ]
    resources = ["*"]
  }
  statement {
    sid       = "ListAccountAlias"
    effect    = "Allow"
    actions   = ["iam:ListAccountAliases"]
    resources = ["*"]
  }
  statement {
    sid       = "ListAllBucket"
    effect    = "Allow"
    actions   = ["s3:ListAllMyBuckets", "s3:GetBucketLocation"]
    resources = ["*"]
  }
  statement {
    sid    = "AllowCleanupQueueAccess"
    effect = "Allow"
    actions = [
      "sqs:SendMessage",
      "sqs:ReceiveMessage",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:GetQueueUrl",
    ]
    resources = [aws_sqs_queue.clean_dlt_load_queue.arn]
  }
  statement {
    sid    = "AllowPublishToAlertsTopic"
    effect = "Allow"
    actions = [
      "sns:Publish",
    ]
    resources = [aws_sns_topic.emds_alerts.arn]
  }
  statement {
    sid    = "AllowLambdaToUseKey"
    effect = "Allow"
    actions = [
      "kms:GenerateDataKey",
      "kms:Decrypt"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role" "load_fms" {
  name               = "load_fms_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "load_fms_lambda_role_policy" {
  name   = "load_fms_lambda_policy"
  policy = data.aws_iam_policy_document.load_fms_lambda_role_policy_document.json
}

resource "aws_iam_role_policy_attachment" "load_fms_output_lambda_policy_attachment" {
  role       = aws_iam_role.load_fms.name
  policy_arn = aws_iam_policy.load_fms_lambda_role_policy.arn
}

module "share_db_with_fms_lambda_role" {
  source                   = "./modules/lakeformation_database_share"
  dbs_to_grant             = toset(["serco_fms${local.db_suffix}"])
  data_bucket_lf_resources = toset([aws_lakeformation_resource.data_bucket.arn])
  role_arn                 = aws_iam_role.load_fms.arn
  de_role_arn              = try(one(data.aws_iam_roles.mod_plat_roles.arns))
}

resource "aws_lakeformation_permissions" "fms_add_create_db" {
  permissions      = ["CREATE_DATABASE", "DROP"]
  principal        = aws_iam_role.load_fms.arn
  catalog_resource = true
}

#-----------------------------------------------------------------------------------
# Load csv Data IAM Role
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "load_historic_csv_lambda_role_policy_document" {
  statement {
    sid    = "S3Permissions"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObjectAttributes",
      "s3:GetObject",
      "s3:DeleteObject",
    ]
    resources = [
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/staging/*",
      "${module.s3-athena-bucket.bucket.arn}/output/*",
      "${module.s3-athena-bucket.bucket.arn}/*",
    ]
  }
  statement {
    sid    = "S3GetPermissions"
    effect = "Allow"
    actions = [
      "s3:GetObjectAttributes",
      "s3:GetObject",
    ]
    resources = [
      "${module.s3-data-bucket.bucket.arn}/*"
    ]
  }
  statement {
    sid    = "S3ListingPermissions"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      module.s3-create-a-derived-table-bucket.bucket.arn
    ]
  }
  statement {
    sid    = "AthenaPermissionsForLoadData"
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:StopQueryExecution"
    ]
    resources = [
      "arn:aws:athena:${data.aws_region.current.region}:${data.aws_caller_identity.current.id}:workgroup/${data.aws_caller_identity.current.id}-default",
    ]
  }
  statement {
    sid    = "GluePermissionsForLoad"
    effect = "Allow"
    actions = [
      "glue:GetTable",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:CreateTable",
      "glue:DeleteTable",
      "glue:CreateDatabase",
      "glue:DeleteDatabase",
      "glue:UpdateTable",
      "glue:GetPartition",
      "glue:GetPartitions",
      "glue:GetCatalog"
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/*/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userDefinedFunction/*/*",
    ]
  }
  statement {
    sid    = "GetDataAccessAndTagsForLakeFormation"
    effect = "Allow"
    actions = [
      "lakeformation:GetDataAccess",
      "lakeformation:GetResourceLFTags",
    ]
    resources = ["*"]
  }
  statement {
    sid       = "ListAccountAlias"
    effect    = "Allow"
    actions   = ["iam:ListAccountAliases"]
    resources = ["*"]
  }
  statement {
    sid       = "ListAllBucket"
    effect    = "Allow"
    actions   = ["s3:ListAllMyBuckets", "s3:GetBucketLocation"]
    resources = ["*"]
  }
}

resource "aws_iam_role" "load_historic_csv" {
  name               = "load_historic_csv_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "load_historic_csv_lambda_role_policy" {
  name   = "load_historic_csv_lambda_policy"
  policy = data.aws_iam_policy_document.load_historic_csv_lambda_role_policy_document.json
}

resource "aws_iam_role_policy_attachment" "load_historic_csv_output_lambda_policy_attachment" {
  role       = aws_iam_role.load_historic_csv.name
  policy_arn = aws_iam_policy.load_historic_csv_lambda_role_policy.arn
}

module "share_lcm_db_with_historic_csv_lambda_role_policy_lambda_role" {
  source                   = "./modules/lakeformation_database_share"
  dbs_to_grant             = toset(["g4s_lcm${local.db_suffix}"])
  data_bucket_lf_resources = toset([aws_lakeformation_resource.data_bucket.arn])
  role_arn                 = aws_iam_role.load_historic_csv.arn
  db_exists                = true ? local.is-production : false
  de_role_arn              = try(one(data.aws_iam_roles.mod_plat_roles.arns))
}

module "share_scram_db_with_historic_csv_lambda_role_policy_lambda_role" {
  source                   = "./modules/lakeformation_database_share"
  dbs_to_grant             = toset(["scram_alcohol_monitoring${local.db_suffix}"])
  data_bucket_lf_resources = toset([aws_lakeformation_resource.data_bucket.arn])
  role_arn                 = aws_iam_role.load_historic_csv.arn
  db_exists                = local.is-development ? false : local.is-preproduction ? false : true
  de_role_arn              = try(one(data.aws_iam_roles.mod_plat_roles.arns))
}

resource "aws_lakeformation_permissions" "historic_csv_add_create_db" {
  permissions      = ["CREATE_DATABASE", "DROP"]
  principal        = aws_iam_role.load_historic_csv.arn
  catalog_resource = true
}

#-----------------------------------------------------------------------------------
# Clean after dlt load IAM Role
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "clean_after_dlt_load_lambda_role_policy_document" {
  statement {
    sid    = "GluePermissionsForCleanup"
    effect = "Allow"
    actions = [
      "glue:GetTables",
      "glue:GetTable",
      "glue:GetDatabase",
      "glue:DeleteTable",
      "glue:DeleteDatabase",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/*/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userDefinedFunction/*/*",
    ]
  }

  statement {
    sid    = "S3PermissionsForCleanup"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
      "s3:DeleteObject",
      "s3:DeleteObjectVersion",
      "s3:GetBucketLocation",
    ]
    resources = [
      module.s3-create-a-derived-table-bucket.bucket.arn,
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/*",
    ]
  }

  statement {
    sid    = "LakeFormationGrantRevoke"
    effect = "Allow"
    actions = [
      "lakeformation:GrantPermissions",
      "lakeformation:RevokePermissions",
      "lakeformation:ListPermissions",
      "lakeformation:GetDataAccess",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role" "clean_after_dlt_load" {
  name               = "clean_after_dlt_load_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "clean_after_dlt_load_lambda_role_policy" {
  name   = "clean_after_dlt_load_lambda_policy"
  policy = data.aws_iam_policy_document.clean_after_dlt_load_lambda_role_policy_document.json
}

resource "aws_iam_role_policy_attachment" "clean_after_dlt_load_lambda_policy_attachment" {
  role       = aws_iam_role.clean_after_dlt_load.name
  policy_arn = aws_iam_policy.clean_after_dlt_load_lambda_role_policy.arn
}

#-----------------------------------------------------------------------------------
# Glue DB Count Metrics IAM Role
#-----------------------------------------------------------------------------------

resource "aws_iam_role" "glue_db_count_metrics" {
  name               = "glue_db_count_metrics"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "glue_db_count_metrics_policy_document" {
  statement {
    sid    = "GlueGetDatabases"
    effect = "Allow"
    actions = [
      "glue:GetDatabases",
      "glue:GetDatabase",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/*",
    ]
  }
}

resource "aws_iam_policy" "glue_db_count_metrics" {
  name        = "glue-db-count-metrics-policy"
  description = "Policy for Lambda to count Glue databases and publish a CloudWatch metric via EMF"
  policy      = data.aws_iam_policy_document.glue_db_count_metrics_policy_document.json
}

resource "aws_iam_role_policy_attachment" "glue_db_count_metrics_policy_attachment" {
  role       = aws_iam_role.glue_db_count_metrics.name
  policy_arn = aws_iam_policy.glue_db_count_metrics.arn
}


#-----------------------------------------------------------------------------------
# Data Cut Back
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "data_cutback_iam_role_policy_document" {
  count = local.is-production || local.is-development ? 1 : 0
  statement {
    sid    = "S3Permissions"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetBucketLocation",
      "s3:ListBucket",
      "s3:PutObject",
    ]

    resources = [
      "arn:aws:s3:::emds-preprod-dms-rds-to-parquet-*",
      "arn:aws:s3:::emds-preprod-dms-rds-to-parquet-*/*",
      "arn:aws:s3:::emds-preprod-data-*",
      "arn:aws:s3:::emds-preprod-data-*/*",
      "arn:aws:s3:::emds-prod-dms-rds-to-parquet-*",
      "arn:aws:s3:::emds-prod-dms-rds-to-parquet-*/*",
      "arn:aws:s3:::emds-prod-data-*",
      "arn:aws:s3:::emds-prod-data-*/*"
    ]
  }
}

resource "aws_iam_role" "data_cutback_iam_role" {
  count              = local.is-production || local.is-development ? 1 : 0
  name               = "data_cutback_iam_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "data_cutback_iam_role_policy" {
  count  = local.is-production || local.is-development ? 1 : 0
  name   = "data_cutback_iam_policy"
  policy = data.aws_iam_policy_document.data_cutback_iam_role_policy_document[0].json
}

resource "aws_iam_role_policy_attachment" "data_cutback_iam_role_policy_attachment" {
  count      = local.is-production || local.is-development ? 1 : 0
  role       = aws_iam_role.data_cutback_iam_role[0].name
  policy_arn = aws_iam_policy.data_cutback_iam_role_policy[0].arn
}


#-----------------------------------------------------------------------------------
# MDSS daily failure digest IAM Role
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "mdss_daily_failure_digest_policy_document" {
  statement {
    sid    = "CloudWatchGetMetricData"
    effect = "Allow"
    actions = [
      "cloudwatch:GetMetricData",
      "cloudwatch:GetMetricStatistics",
      "cloudwatch:ListMetrics",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "AllowPublishToAlertsTopic"
    effect = "Allow"
    actions = [
      "sns:Publish",
    ]
    resources = [aws_sns_topic.emds_alerts.arn]
  }

  statement {
    sid    = "AllowUseOfAlertsKmsKey"
    effect = "Allow"
    actions = [
      "kms:GenerateDataKey*",
      "kms:GenerateDataKey",
      "kms:Decrypt",
    ]
    resources = [aws_kms_key.emds_alerts.arn]
  }

  statement {
    sid    = "ReadGitHubAppSecret"
    effect = "Allow"
    actions = [
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetSecretValue",
    ]
    resources = [
      module.live_feed_github_app.secret_arn,
    ]
  }

  statement {
    sid    = "AllowSendAlarmDebounceConfirmations"
    effect = "Allow"
    actions = [
      "sqs:SendMessage",
    ]
    resources = [
      aws_sqs_queue.cloudwatch_alarm_debounce.arn,
    ]
  }

  statement {
    sid    = "AllowConsumeAlarmDebounceConfirmations"
    effect = "Allow"
    actions = [
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:ReceiveMessage",
    ]
    resources = [
      aws_sqs_queue.cloudwatch_alarm_debounce.arn,
    ]
  }

  statement {
    sid    = "AllowReadCloudWatchAlarmState"
    effect = "Allow"
    actions = [
      "cloudwatch:DescribeAlarms",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "ReadDownstreamReconciliationStatus"
    effect = "Allow"

    actions = [
      "s3:GetObject",
    ]

    resources = [
      "${module.s3-logging-bucket.bucket.arn}/downstream-reconciliation/${local.environment_shorthand}/*/status/*.json",
    ]
  }

  statement {
    sid    = "ReadLiveFeedGitHubAppSecret"
    effect = "Allow"

    actions = [
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetSecretValue",
    ]

    resources = [
      module.live_feed_github_app.secret_arn,
    ]
  }
}

resource "aws_iam_role" "mdss_daily_failure_digest" {
  name               = "mdss_daily_failure_digest_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "mdss_daily_failure_digest" {
  name   = "mdss_daily_failure_digest_lambda_policy"
  policy = data.aws_iam_policy_document.mdss_daily_failure_digest_policy_document.json
}

resource "aws_iam_role_policy_attachment" "mdss_daily_failure_digest_attach" {
  role       = aws_iam_role.mdss_daily_failure_digest.name
  policy_arn = aws_iam_policy.mdss_daily_failure_digest.arn
}

#-----------------------------------------------------------------------------------
# Copy data from test to dev or prod to preprod
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "cross_account_copy" {
  count = local.is-test || local.is-production ? 1 : 0
  statement {
    sid    = "AccessToCrossAccountBucket"
    effect = "Allow"
    actions = [
      "kms:Encrypt",
      "kms:Decrypt",
      "kms:ReEncrypt*",
      "kms:GenerateDataKey*",
      "kms:DescribeKey"
    ]
    resources = [local.cross_account_kms]
  }
  statement {
    sid    = "AccessToInAccountBucket"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetObjectTagging"
    ]
    resources = ["${module.s3-data-bucket.bucket.arn}/*"]
  }
  statement {
    sid    = "AllowDumpToExternalBuckets"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:PutObjectAcl"
    ]
    resources = [local.cross_account_bucket]
  }
}

resource "aws_iam_role" "cross_account_copy" {
  count              = local.is-test || local.is-production ? 1 : 0
  name               = "cross_account_copy_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "cross_account_copy" {
  count  = local.is-test || local.is-production ? 1 : 0
  name   = "cross_account_copy_lambda_policy"
  policy = data.aws_iam_policy_document.cross_account_copy[0].json
}

resource "aws_iam_role_policy_attachment" "cross_account_copy" {
  count      = local.is-test || local.is-production ? 1 : 0
  role       = aws_iam_role.cross_account_copy[0].name
  policy_arn = aws_iam_policy.cross_account_copy[0].arn
}

#-----------------------------------------------------------------------------------
# EARS SARS
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "ears_sars_iam_role_policy_document" {
  count = local.is-development || local.is-preproduction || local.is-production ? 1 : 0

  statement {
    sid       = "ListAccountAlias"
    effect    = "Allow"
    actions   = ["iam:ListAccountAliases"]
    resources = ["*"]
  }
  statement {
    sid       = "S3BucketPerms"
    effect    = "Allow"
    actions   = ["s3:ListAllMyBuckets", "s3:GetBucketLocation"]
    resources = ["*"]
  }

  statement {
    sid     = "S3LoggingBucketPerms"
    effect  = "Allow"
    actions = ["s3:PutObject", "s3:GetObject", "s3:PutObjectAcl"]
    resources = [
      "${module.s3-logging-bucket.bucket.arn}/ears_sars/*",
      module.s3-logging-bucket.bucket.arn,
      "${module.s3-athena-bucket.bucket.arn}/output/*",
      module.s3-athena-bucket.bucket.arn,
    ]
  }

  statement {
    sid     = "S3OutputsBucketPerms"
    effect  = "Allow"
    actions = ["s3:PutObject", "s3:GetObject", "s3:PutObjectAcl"]
    resources = [
      "${module.s3-ears-sars-bucket.bucket.arn}/*",
      module.s3-ears-sars-bucket.bucket.arn
    ]
  }

  statement {
    sid    = "S3PermissionsReportBuckets"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetBucketLocation",
      "s3:ListBucket",
    ]
    resources = [
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/data/prod/models/*",
      module.s3-create-a-derived-table-bucket.bucket.arn
    ]
  }

  statement {
    sid    = "S3PermissionsUnstructured"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetBucketLocation",
      "s3:ListBucket",
    ]
    resources = [
      "${module.s3-data-bucket.bucket.arn}/g4s/atrium_unstructured/*",
      "${module.s3-data-bucket.bucket.arn}/capita/blob_storage/*",
      module.s3-data-bucket.bucket.arn
    ]
  }

  statement {
    sid    = "AthenaQueryExecution"
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:StopQueryExecution",
      "athena:GetWorkGroup"
    ]
    resources = [
      aws_athena_workgroup.ears_sars.arn
    ]
  }

  statement {
    sid    = "GlueMetadataRead"
    effect = "Allow"
    actions = [
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:GetTable",
      "glue:GetTables",
      "glue:GetPartition",
      "glue:GetPartitions"
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/*"
    ]
  }

  statement {
    sid    = "AllowZipStepFunctionExecution"
    effect = "Allow"
    actions = [
      "states:StartSyncExecution",
      "states:DescribeExecution"
    ]
    resources = [
      module.get_zipped_file_api.arn,
      "${module.get_zipped_file_api.arn}:*"
    ]
  }

  statement {
    sid    = "GetDataAccessAndTagsForLakeFormation"
    effect = "Allow"
    actions = [
      "lakeformation:GetDataAccess",
      "lakeformation:GetResourceLFTags",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role" "ears_sars_iam_role" {
  count              = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  name               = "ears_sars_iam_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "ears_sars_iam_role_policy" {
  count  = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  name   = "ears_sars_iam_policy"
  policy = data.aws_iam_policy_document.ears_sars_iam_role_policy_document[0].json
}

resource "aws_iam_role_policy_attachment" "ears_sars_iam_role_policy_attachment" {
  count      = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  role       = aws_iam_role.ears_sars_iam_role[0].name
  policy_arn = aws_iam_policy.ears_sars_iam_role_policy[0].arn
}

resource "aws_lakeformation_permissions" "ears_sars_db_permissions" {
  for_each  = local.is-preproduction || local.is-production ? toset(local.ears_sars_athena_dbs) : []
  principal = aws_iam_role.ears_sars_iam_role[0].arn

  database {
    name = each.value
  }

  permissions = ["DESCRIBE"]
}
resource "aws_lakeformation_permissions" "ears_sars_table_permissions" {
  for_each  = local.is-preproduction || local.is-production ? toset(local.ears_sars_athena_dbs) : []
  principal = aws_iam_role.ears_sars_iam_role[0].arn

  table {
    database_name = each.value
    wildcard      = true
  }

  permissions = ["SELECT", "DESCRIBE"]
}

resource "aws_lakeformation_permissions" "ears_sars_datalake_location" {
  count     = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  principal = aws_iam_role.ears_sars_iam_role[0].arn

  data_location {
    arn = module.s3-data-bucket.bucket.arn
  }

  permissions = ["DATA_LOCATION_ACCESS"]
}

#-----------------------------------------------------------------------------------
# Iceberg table maint
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "iceberg_table_maintenance_iam_role_policy_document" {
  count = local.is-development || local.is-preproduction ? 1 : 0

  statement {
    sid    = "AthenaQueryPermissions"
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:GetDataCatalog",
      "athena:GetWorkGroup"
    ]
    resources = [
      "arn:aws:athena:${data.aws_region.current.name}:${local.env_account_id}:workgroup/*",
      "arn:aws:athena:${data.aws_region.current.name}:${local.env_account_id}:datacatalog/*"
    ]
  }

  statement {
    sid    = "GlueMetadataUpdate"
    effect = "Allow"
    actions = [
      "glue:GetDatabase",
      "glue:GetTable",
      "glue:UpdateTable",
      "glue:GetPartitions"
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:database/g4s_tasking",
      "arn:aws:glue:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:table/g4s_tasking/tbl_answers"
    ]
  }

  statement {
    sid    = "S3DataAndResultsAccess"
    effect = "Allow"
    actions = [
      "s3:GetBucketLocation",
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
      "s3:ListBucketMultipartUploads",
      "s3:AbortMultipartUpload",
      "s3:ListMultipartUploadParts"
    ]
    resources = [
      # The Data Bucket
      module.s3-create-a-derived-table-bucket.bucket.arn,
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/*",

      # The Query Results Bucket
      module.s3-athena-bucket.bucket.arn,
      "${module.s3-athena-bucket.bucket.arn}/*"
    ]
  }
}


resource "aws_iam_role" "iceberg_table_maintenance_iam_role" {
  count              = local.is-development || local.is-preproduction ? 1 : 0
  name               = "iceberg_table_maintenance_iam_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "iceberg_table_maintenance_iam_role_policy" {
  count  = local.is-development || local.is-preproduction ? 1 : 0
  name   = "iceberg_table_maintenance_iam_policy"
  policy = data.aws_iam_policy_document.iceberg_table_maintenance_iam_role_policy_document[0].json
}

resource "aws_iam_role_policy_attachment" "iceberg_table_maintenance_iam_role_policy_attachment" {
  count      = local.is-development || local.is-preproduction ? 1 : 0
  role       = aws_iam_role.iceberg_table_maintenance_iam_role[0].name
  policy_arn = aws_iam_policy.iceberg_table_maintenance_iam_role_policy[0].arn
}

# ------------------------------------------------------------------------------
# IAM role + policy for the alarm threader lambda
# ------------------------------------------------------------------------------

resource "aws_iam_role" "cloudwatch_alarm_threader" {
  name               = "cloudwatch_alarm_threader_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "cloudwatch_alarm_threader_policy_document" {
  statement {
    sid    = "S3StateAccess"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = [
      "arn:aws:s3:::${local.alarm_thread_state_bucket}/${local.alarm_thread_state_prefix}/${local.environment_shorthand}/*"
    ]
  }

  statement {
    sid    = "AllowPublishToAlertsTopic"
    effect = "Allow"
    actions = [
      "sns:Publish",
    ]
    resources = [aws_sns_topic.emds_alerts.arn]
  }

  statement {
    sid    = "AllowUseOfAlertsKmsKey"
    effect = "Allow"
    actions = [
      "kms:GenerateDataKey",
      "kms:GenerateDataKey*",
      "kms:Decrypt",
    ]
    resources = [aws_kms_key.emds_alerts.arn]
  }

  statement {
    sid    = "AllowStartStagingDbJanitorWorkflow"
    effect = "Allow"
    actions = [
      "states:StartExecution",
    ]
    resources = [aws_sfn_state_machine.staging_db_janitor.arn]
  }

  statement {
    sid    = "AllowStartLandingDlqRedriverWorkflow"
    effect = "Allow"
    actions = [
      "states:StartExecution",
    ]
    resources = [
      aws_sfn_state_machine.landing_dlq_redriver.arn,
    ]
  }
  statement {
    sid    = "AllowSendIncidentEvents"
    effect = "Allow"
    actions = [
      "sqs:SendMessage",
    ]
    resources = [
      aws_sqs_queue.live_feed_incident_events.arn,
    ]
  }

  statement {
    sid    = "ReadDownstreamReconciliationStatus"
    effect = "Allow"

    actions = [
      "s3:GetObject",
    ]

    resources = [
      "${module.s3-logging-bucket.bucket.arn}/downstream-reconciliation/${local.environment_shorthand}/*/status/*.json",
    ]
  }
}

resource "aws_iam_policy" "cloudwatch_alarm_threader" {
  name   = "cloudwatch_alarm_threader_lambda_policy"
  policy = data.aws_iam_policy_document.cloudwatch_alarm_threader_policy_document.json
}

resource "aws_iam_role_policy_attachment" "cloudwatch_alarm_threader_attach" {
  role       = aws_iam_role.cloudwatch_alarm_threader.name
  policy_arn = aws_iam_policy.cloudwatch_alarm_threader.arn
}



# ------------------------------------------------------------------------------
# Fan Out Tags
# ------------------------------------------------------------------------------

resource "aws_iam_role" "fan_out_tags" {
  name               = "fan_out_tags_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "fan_out_tags_policy_document" {
  statement {
    sid    = "S3Access"
    effect = "Allow"
    actions = [
      "s3:GetObjectTagging",
    ]
    resources = [
      "${module.s3-raw-formatted-data-bucket.bucket.arn}/*"
    ]
  }
  statement {
    sid    = "ListRawFormattedBucket"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      module.s3-raw-formatted-data-bucket.bucket.arn,
    ]
  }

  statement {
    sid    = "AllowSendMessagesToQueue"
    effect = "Allow"
    actions = [
      "sqs:SendMessage",
    ]
    resources = [module.load_fms_event_queue.sqs_queue.arn]
  }
}

resource "aws_iam_policy" "fan_out_tags" {
  name   = "fan_out_tags_lambda_policy"
  policy = data.aws_iam_policy_document.fan_out_tags_policy_document.json
}

resource "aws_iam_role_policy_attachment" "fan_out_tags_attach" {
  role       = aws_iam_role.fan_out_tags.name
  policy_arn = aws_iam_policy.fan_out_tags.arn
}

#-----------------------------------------------------------------------------------
# MDSS reconciler IAM Role
#-----------------------------------------------------------------------------------

resource "aws_iam_role" "mdss_reconciler" {
  name               = "mdss_reconciler_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "mdss_reconciler_lambda_role_policy_document" {
  statement {
    sid    = "ListRawFormattedBucket"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      module.s3-raw-formatted-data-bucket.bucket.arn,
    ]
  }

  statement {
    sid    = "ListMetadataBucketForManifestMarkers"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      module.s3-metadata-bucket.bucket.arn,
    ]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values = [
        "mdss-manifest/current/${local.environment_shorthand}/*",
      ]
    }
  }

  statement {
    sid    = "ReadWriteManifestMarkers"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
    ]
    resources = [
      "${module.s3-metadata-bucket.bucket.arn}/mdss-manifest/*",
    ]
  }

  statement {
    sid    = "SendRedriveMessagesToLoadMdssQueue"
    effect = "Allow"
    actions = [
      "sqs:SendMessage",
    ]
    resources = [
      module.load_mdss_event_queue.sqs_queue.arn,
    ]
  }

  statement {
    sid    = "AllowUseOfMetadataBucketKmsKey"
    effect = "Allow"
    actions = [
      "kms:GenerateDataKey",
      "kms:Decrypt",
    ]
    resources = [
      module.kms_metadata_key.key_arn,
    ]
  }
}

resource "aws_iam_policy" "mdss_reconciler_lambda_role_policy" {
  name   = "mdss_reconciler_lambda_policy"
  policy = data.aws_iam_policy_document.mdss_reconciler_lambda_role_policy_document.json
}

resource "aws_iam_role_policy_attachment" "mdss_reconciler_lambda_policy_attachment" {
  role       = aws_iam_role.mdss_reconciler.name
  policy_arn = aws_iam_policy.mdss_reconciler_lambda_role_policy.arn
}

#-----------------------------------------------------------------------------------
# MDSS received-files reconciler IAM Role
#-----------------------------------------------------------------------------------

resource "aws_iam_role" "mdss_received_files_reconciler" {
  name               = "mdss_received_files_reconciler_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "mdss_received_files_reconciler_policy_document" {
  statement {
    sid    = "ListReceivedMdssFiles"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      module.s3-received-files-bucket.bucket.arn,
    ]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values = [
        "allied/mdss/*",
      ]
    }
  }

  statement {
    sid    = "ListMetadataBucketForReceivedManifestMarkers"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      module.s3-metadata-bucket.bucket.arn,
    ]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values = [
        "mdss-received-manifest/current/${local.environment_shorthand}/*",
      ]
    }
  }

  statement {
    sid    = "ReadWriteReceivedManifestMarkers"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
    ]
    resources = [
      "${module.s3-metadata-bucket.bucket.arn}/mdss-received-manifest/*",
    ]
  }

  statement {
    sid    = "SendRedriveMessagesToScanQueue"
    effect = "Allow"
    actions = [
      "sqs:SendMessage",
    ]
    resources = [
      module.virus_scan_file_sqs.sqs_queue.arn,
    ]
  }

  statement {
    sid    = "AllowUseOfMetadataBucketKmsKey"
    effect = "Allow"
    actions = [
      "kms:GenerateDataKey",
      "kms:Decrypt",
    ]
    resources = [
      module.kms_metadata_key.key_arn,
    ]
  }
}

resource "aws_iam_policy" "mdss_received_files_reconciler" {
  name   = "mdss_received_files_reconciler_lambda_policy"
  policy = data.aws_iam_policy_document.mdss_received_files_reconciler_policy_document.json
}

resource "aws_iam_role_policy_attachment" "mdss_received_files_reconciler" {
  role       = aws_iam_role.mdss_received_files_reconciler.name
  policy_arn = aws_iam_policy.mdss_received_files_reconciler.arn
}

#-----------------------------------------------------------------------------------
# Staging DB janitor IAM Role
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "staging_db_janitor_policy_document" {
  statement {
    sid    = "GluePermissionsForCleanup"
    effect = "Allow"
    actions = [
      "glue:GetDatabases",
      "glue:GetDatabase",
      "glue:GetTables",
      "glue:GetTable",
      "glue:DeleteTable",
      "glue:DeleteDatabase",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/*/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:userDefinedFunction/*/*",
    ]
  }

  statement {
    sid    = "S3PermissionsForCleanup"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
      "s3:DeleteObject",
      "s3:DeleteObjectVersion",
      "s3:GetBucketLocation",
    ]
    resources = [
      module.s3-create-a-derived-table-bucket.bucket.arn,
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/*",
    ]
  }

  statement {
    sid    = "S3StateAccess"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = [
      "arn:aws:s3:::${local.alarm_thread_state_bucket}/${local.alarm_thread_state_prefix}/${local.environment_shorthand}/*"
    ]
  }

  statement {
    sid    = "LakeFormationGrantRevoke"
    effect = "Allow"
    actions = [
      "lakeformation:GrantPermissions",
      "lakeformation:RevokePermissions",
      "lakeformation:ListPermissions",
      "lakeformation:GetDataAccess",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "AllowPublishToAlertsTopic"
    effect = "Allow"
    actions = [
      "sns:Publish",
    ]
    resources = [aws_sns_topic.emds_alerts.arn]
  }

  statement {
    sid    = "AllowUseOfAlertsKmsKey"
    effect = "Allow"
    actions = [
      "kms:GenerateDataKey",
      "kms:GenerateDataKey*",
      "kms:Decrypt",
    ]
    resources = [aws_kms_key.emds_alerts.arn]
  }
}

resource "aws_iam_role" "staging_db_janitor" {
  name               = "staging_db_janitor_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "staging_db_janitor" {
  name   = "staging_db_janitor_lambda_policy"
  policy = data.aws_iam_policy_document.staging_db_janitor_policy_document.json
}

resource "aws_iam_role_policy_attachment" "staging_db_janitor_attach" {
  role       = aws_iam_role.staging_db_janitor.name
  policy_arn = aws_iam_policy.staging_db_janitor.arn
}

# ----------------------------------------------------------------------------------------
# create p1 export
# ----------------------------------------------------------------------------------------

module "create_p1_export_iam_policy" {
  source = "terraform-aws-modules/iam/aws//modules/iam-policy"

  name        = "create_p1_export"
  path        = "/"
  description = "Policy for creating P1 export"

  policy = data.aws_iam_policy_document.p1_export_airflow.json

  tags = local.tags
}

module "create_p1_export_iam_role" {
  source = "terraform-aws-modules/iam/aws//modules/iam-role"

  name = "create_p1_export"

  trust_policy_permissions = {
    TrustRoleAndServiceToAssume = {
      actions = [
        "sts:AssumeRole",
      ]
      principals = [{
        type = "Service"
        identifiers = [
          "lambda.amazonaws.com",
        ]
      }]
    }
  }

  policies = {
    main_policy = module.create_p1_export_iam_policy.arn
  }

  tags = local.tags
}
resource "aws_lakeformation_permissions" "lambda_p1_s3_access" {
  principal   = module.create_p1_export_iam_role.arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = aws_lakeformation_resource.data_bucket.arn
  }
}

resource "aws_lakeformation_permissions" "lambda_p1_database_access" {
  principal   = module.create_p1_export_iam_role.arn
  permissions = ["DESCRIBE"]
  database {
    name = "allied_mdss${local.db_suffix}"
  }
}

resource "aws_lakeformation_permissions" "lambda_p1_table_access" {
  principal   = module.create_p1_export_iam_role.arn
  permissions = ["SELECT"]
  table {
    database_name = "allied_mdss${local.db_suffix}"
    wildcard      = true
  }
}


# ----------------------------------------------------------------------------------------
# update p1 export
# ----------------------------------------------------------------------------------------

module "update_p1_export_iam_role" {
  count  = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  source = "terraform-aws-modules/iam/aws//modules/iam-role"
  name   = "update_p1_export"

  trust_policy_permissions = {
    TrustRoleAndServiceToAssume = {
      actions = [
        "sts:AssumeRole",
      ]
      principals = [{
        type = "Service"
        identifiers = [
          "lambda.amazonaws.com",
        ]
      }]
    }
  }

  policies = {
    main_policy = module.create_p1_export_iam_policy.arn
  }

  tags = local.tags
}

resource "aws_lakeformation_permissions" "lambda_update_p1_s3_access" {
  count       = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  principal   = module.update_p1_export_iam_role[0].arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = aws_lakeformation_resource.data_bucket.arn
  }
}

resource "aws_lakeformation_permissions" "lambda_update_p1_database_access" {
  count       = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  principal   = module.update_p1_export_iam_role[0].arn
  permissions = ["DESCRIBE"]
  database {
    name = "allied_mdss${local.db_suffix}"
  }
}

resource "aws_lakeformation_permissions" "lambda_update_p1_table_access" {
  count       = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  principal   = module.update_p1_export_iam_role[0].arn
  permissions = ["SELECT"]
  table {
    database_name = "allied_mdss${local.db_suffix}"
    wildcard      = true
  }
}


#-----------------------------------------------------------------------------------
# Landing DLQ redriver IAM Role
#-----------------------------------------------------------------------------------

resource "aws_iam_role" "landing_dlq_redriver" {
  name               = "landing_dlq_redriver_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "landing_dlq_redriver_policy_document" {
  statement {
    sid    = "AllowQueueLookup"
    effect = "Allow"

    actions = [
      "sqs:GetQueueUrl",
    ]

    resources = ["*"]
  }

  statement {
    sid    = "AllowLandingDlqRedrive"
    effect = "Allow"

    actions = [
      "sqs:ChangeMessageVisibility",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:ReceiveMessage",
      "sqs:SendMessage",
    ]

    resources = local.landing_dlq_redriver_queue_arns
  }

  statement {
    sid    = "AllowLandingFailureLogLookup"
    effect = "Allow"

    actions = [
      "logs:DescribeLogStreams",
      "logs:FilterLogEvents",
      "logs:GetLogEvents",
      "logs:GetQueryResults",
      "logs:StartQuery",
      "logs:StopQuery",
    ]

    resources = ["*"]
  }

  statement {
    sid    = "AllowAlarmThreadStateRead"
    effect = "Allow"

    actions = [
      "s3:GetObject",
    ]

    resources = [
      "arn:aws:s3:::${local.alarm_thread_state_bucket}/${local.alarm_thread_state_prefix}/${local.environment_shorthand}/*"
    ]
  }

  statement {
    sid    = "AllowPublishToAlertsTopic"
    effect = "Allow"

    actions = [
      "sns:Publish",
    ]

    resources = [
      aws_sns_topic.emds_alerts.arn,
    ]
  }

  statement {
    sid    = "AllowUseOfAlertsKmsKey"
    effect = "Allow"

    actions = [
      "kms:Decrypt",
      "kms:GenerateDataKey",
      "kms:GenerateDataKey*",
    ]

    resources = [
      aws_kms_key.emds_alerts.arn,
    ]
  }
}

resource "aws_iam_policy" "landing_dlq_redriver" {
  name   = "landing_dlq_redriver_lambda_policy"
  policy = data.aws_iam_policy_document.landing_dlq_redriver_policy_document.json
}

resource "aws_iam_role_policy_attachment" "landing_dlq_redriver_attach" {
  role       = aws_iam_role.landing_dlq_redriver.name
  policy_arn = aws_iam_policy.landing_dlq_redriver.arn
}

# ------------------------------------------------------------------------------
# Merge load lambda role
# ------------------------------------------------------------------------------

resource "aws_iam_role" "merge_load_position" {
  name               = "merge_load_position_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_role" "merge_load_event" {
  name               = "merge_load_event_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_role" "merge_load_ac" {
  name               = "merge_load_ac_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_role" "merge_load_emdi" {
  name               = "merge_load_emdi_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "merge_load_policy_document" {
  statement {
    sid    = "AthenaPermissions"
    effect = "Allow"
    actions = [
      "athena:GetDataCatalog",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:GetWorkGroup",
      "athena:StartQueryExecution",
      "athena:StopQueryExecution",
      "athena:CreatePreparedStatement",
      "athena:UpdatePreparedStatement",
      "athena:GetPreparedStatement",
      "athena:ListPreparedStatements",
      "athena:DeletePreparedStatement",
    ]
    resources = [
      "arn:aws:athena:${data.aws_region.current.name}:${local.env_account_id}:workgroup/*",
      "arn:aws:athena:${data.aws_region.current.name}:${local.env_account_id}:datacatalog/*"
    ]
  }
  statement {
    actions   = ["athena:ListWorkGroups"]
    resources = ["*"]
  }
  statement {
    actions   = ["lakeformation:GetDataAccess"]
    resources = ["*"]
  }
  statement {
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
      "s3:ListMultipartUploadParts",
      "s3:GetBucketLocation",
    ]
    resources = [
      module.s3-athena-bucket.bucket.arn,
      "${module.s3-athena-bucket.bucket.arn}/*",
      "${module.s3-athena-bucket.bucket.arn}/output/*",
      module.s3-create-a-derived-table-bucket.bucket.arn,
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/*"
    ]

  }
  statement {
    sid       = "S3BucketPerms"
    effect    = "Allow"
    actions   = ["s3:ListAllMyBuckets"]
    resources = ["*"]
  }
  statement {
    sid    = "GluePermissions"
    effect = "Allow"
    actions = [
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:GetTable",
      "glue:GetTables",
      "glue:GetPartition",
      "glue:GetPartitions",
      "glue:UpdateTable",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/*/*",
    ]
  }
}

resource "aws_iam_policy" "merge_load" {
  name   = "merge_load_lambda_policy"
  policy = data.aws_iam_policy_document.merge_load_policy_document.json
}

# merge load position
resource "aws_iam_role_policy_attachment" "merge_load_position_attach" {
  role       = aws_iam_role.merge_load_position.name
  policy_arn = aws_iam_policy.merge_load.arn
}


resource "aws_lakeformation_permissions" "merge_load_position_lambda_database_access" {
  for_each    = toset(local.load_lambda_databases)
  principal   = aws_iam_role.merge_load_position.arn
  permissions = ["DESCRIBE"]
  database {
    name = each.value
  }
}

resource "aws_lakeformation_permissions" "merge_load_position_lambda_table_access" {
  for_each    = toset(local.load_lambda_databases)
  principal   = aws_iam_role.merge_load_position.arn
  permissions = ["SELECT", "INSERT", "ALTER", "DESCRIBE"]
  table {
    database_name = each.value
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "merge_load_position_lambda_s3_access" {
  count       = 1
  principal   = aws_iam_role.merge_load_position.arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = aws_lakeformation_resource.data_bucket.arn
  }
}

# merge load ac
resource "aws_iam_role_policy_attachment" "merge_load_ac_attach" {
  role       = aws_iam_role.merge_load_ac.name
  policy_arn = aws_iam_policy.merge_load.arn
}


resource "aws_lakeformation_permissions" "merge_load_ac_lambda_database_access" {
  for_each    = toset(local.load_lambda_databases)
  principal   = aws_iam_role.merge_load_ac.arn
  permissions = ["DESCRIBE"]
  database {
    name = each.value
  }
}

resource "aws_lakeformation_permissions" "merge_load_ac_lambda_table_access" {
  for_each    = toset(local.load_lambda_databases)
  principal   = aws_iam_role.merge_load_ac.arn
  permissions = ["SELECT", "INSERT", "ALTER", "DESCRIBE"]
  table {
    database_name = each.value
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "merge_load_ac_lambda_s3_access" {
  count       = 1
  principal   = aws_iam_role.merge_load_ac.arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = aws_lakeformation_resource.data_bucket.arn
  }
}

# merge load event
resource "aws_iam_role_policy_attachment" "merge_load_event_attach" {
  role       = aws_iam_role.merge_load_event.name
  policy_arn = aws_iam_policy.merge_load.arn
}


resource "aws_lakeformation_permissions" "merge_load_event_lambda_database_access" {
  for_each    = toset(local.load_lambda_databases)
  principal   = aws_iam_role.merge_load_event.arn
  permissions = ["DESCRIBE"]
  database {
    name = each.value
  }
}

resource "aws_lakeformation_permissions" "merge_load_event_lambda_table_access" {
  for_each    = toset(local.load_lambda_databases)
  principal   = aws_iam_role.merge_load_event.arn
  permissions = ["SELECT", "INSERT", "ALTER", "DESCRIBE"]
  table {
    database_name = each.value
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "merge_load_event_lambda_s3_access" {
  count       = 1
  principal   = aws_iam_role.merge_load_event.arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = aws_lakeformation_resource.data_bucket.arn
  }
}

# merge load emdi
resource "aws_iam_role_policy_attachment" "merge_load_emdi_attach" {
  role       = aws_iam_role.merge_load_emdi.name
  policy_arn = aws_iam_policy.merge_load.arn
}

data "aws_iam_policy_document" "merge_load_emdi_queue_policy_document" {
  statement {
    sid    = "ConsumeEmdiMergeQueue"
    effect = "Allow"

    actions = [
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:ReceiveMessage",
    ]

    resources = [
      aws_sqs_queue.merge_emdi_position.arn,
    ]
  }

  statement {
    sid    = "CompleteEmdiMergeCallback"
    effect = "Allow"

    actions = [
      "states:SendTaskFailure",
      "states:SendTaskSuccess",
    ]

    resources = ["*"]
  }
}

resource "aws_iam_policy" "merge_load_emdi_queue" {
  name   = "merge_load_emdi_queue_policy"
  policy = data.aws_iam_policy_document.merge_load_emdi_queue_policy_document.json
}

resource "aws_iam_role_policy_attachment" "merge_load_emdi_queue_attach" {
  role       = aws_iam_role.merge_load_emdi.name
  policy_arn = aws_iam_policy.merge_load_emdi_queue.arn
}

data "aws_iam_policy_document" "merge_load_emdi_test_tag_allowlist" {
  count = local.is-test ? 1 : 0

  statement {
    sid    = "ReadEmdiTestTagAllowlist"
    effect = "Allow"

    actions = [
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetSecretValue",
    ]

    resources = [
      aws_secretsmanager_secret.emdi_test_tag_allowlist[0].arn,
    ]
  }
}

resource "aws_iam_policy" "merge_load_emdi_test_tag_allowlist" {
  count = local.is-test ? 1 : 0

  name   = "merge_load_emdi_test_tag_allowlist_policy"
  policy = data.aws_iam_policy_document.merge_load_emdi_test_tag_allowlist[0].json
}

resource "aws_iam_role_policy_attachment" "merge_load_emdi_test_tag_allowlist" {
  count = local.is-test ? 1 : 0

  role       = aws_iam_role.merge_load_emdi.name
  policy_arn = aws_iam_policy.merge_load_emdi_test_tag_allowlist[0].arn
}


resource "aws_lakeformation_permissions" "merge_load_emdi_lambda_database_access" {
  for_each    = toset(local.load_lambda_databases)
  principal   = aws_iam_role.merge_load_emdi.arn
  permissions = ["DESCRIBE"]
  database {
    name = each.value
  }
}

resource "aws_lakeformation_permissions" "merge_load_emdi_lambda_table_access" {
  for_each    = toset(local.load_lambda_databases)
  principal   = aws_iam_role.merge_load_emdi.arn
  permissions = ["SELECT", "INSERT", "ALTER", "DESCRIBE"]
  table {
    database_name = each.value
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "merge_load_emdi_lambda_s3_access" {
  count       = 1
  principal   = aws_iam_role.merge_load_emdi.arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = aws_lakeformation_resource.data_bucket.arn
  }
}

# -----------------------------------------------------------------------------------
# Macie Unstructured Job
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "macie_unstructured_job_iam_role_policy_document" {
  count = local.is-development ? 1 : 0
  statement {
    sid    = "MacieJobManagement"
    effect = "Allow"
    actions = [
      "macie2:ListClassificationJobs",
      "macie2:CreateClassificationJob"
    ]
    resources = [
      "*"
    ]
  }
}

resource "aws_iam_role" "macie_unstructured_job_iam_role" {
  count              = local.is-development ? 1 : 0
  name               = "macie_unstructured_job_iam_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "macie_unstructured_job_iam_role_policy" {
  count  = local.is-development ? 1 : 0
  name   = "macie_unstructured_job_iam_policy"
  policy = data.aws_iam_policy_document.macie_unstructured_job_iam_role_policy_document[0].json
}

resource "aws_iam_role_policy_attachment" "macie_unstructured_job_iam_role_policy_attachment" {
  count      = local.is-development ? 1 : 0
  role       = aws_iam_role.macie_unstructured_job_iam_role[0].name
  policy_arn = aws_iam_policy.macie_unstructured_job_iam_role_policy[0].arn
}


# -----------------------------------------------------------------------------------
# Specials Ingestion
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "specials_ingestion_lambda_role_policy_document" {
  statement {
    sid    = "S3Permissions"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObjectAttributes",
      "s3:GetObject",
      "s3:ListBucket",
      "s3:GetBucketLocation",
    ]
    resources = [
      "${module.s3-json-directory-structure-bucket.bucket.arn}/*",
      module.s3-json-directory-structure-bucket.bucket.arn,
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/staging/*",
      module.s3-create-a-derived-table-bucket.bucket.arn,
      "${module.s3-athena-bucket.bucket.arn}/*",
      module.s3-athena-bucket.bucket.arn,
    ]
  }

  statement {
    sid    = "AthenaPermissionsForLoadData"
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:StopQueryExecution"
    ]
    resources = [
      "arn:aws:athena:${data.aws_region.current.region}:${data.aws_caller_identity.current.id}:workgroup/*",
      "arn:aws:athena:${data.aws_region.current.region}:${data.aws_caller_identity.current.id}:datacatalog/*"
    ]
  }
  statement {
    sid    = "GluePermissionsForLoad"
    effect = "Allow"
    actions = [
      "glue:GetTable",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:CreateTable",
      "glue:CreateDatabase",
      "glue:UpdateTable",
      "glue:GetPartition",
      "glue:GetPartitions",
      "glue:GetCatalog"
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:table/*/*",
    ]
  }
  statement {
    sid    = "GetDataAccessAndTagsForLakeFormation"
    effect = "Allow"
    actions = [
      "lakeformation:GetDataAccess",
      "lakeformation:GetResourceLFTags",
    ]
    resources = ["*"]
  }
}

resource "aws_iam_role" "ingest_specials_data" {
  name               = "ingestion_specials_data_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "ingest_specials_lambda_role_policy" {
  name   = "ingest_specials_lambda_policy"
  policy = data.aws_iam_policy_document.specials_ingestion_lambda_role_policy_document.json
}

resource "aws_iam_role_policy_attachment" "lingest_specials_policy_attachment" {
  role       = aws_iam_role.ingest_specials_data.name
  policy_arn = aws_iam_policy.ingest_specials_lambda_role_policy.arn
}

module "share_dbs_with_specials_ingestion_lambda_role" {
  source                   = "./modules/lakeformation_database_share"
  dbs_to_grant             = toset(local.historic_source_dbs)
  data_bucket_lf_resources = toset([aws_lakeformation_resource.data_bucket.arn])
  role_arn                 = aws_iam_role.ingest_specials_data.arn
  db_exists                = true
  de_role_arn              = null
}

resource "aws_lakeformation_permissions" "specials_ingestion_lambda_add_create_db" {
  permissions      = ["CREATE_DATABASE", "DROP"]
  principal        = aws_iam_role.ingest_specials_data.arn
  catalog_resource = true
}

# ---------------------------------
# GDPR Unstructured Control Lambda
# ---------------------------------

data "aws_iam_policy_document" "gdpr_unstructured_control_lambda_iam_role_policy_document" {
  count = local.is-development || local.is-preproduction || local.is-production ? 1 : 0

  statement {
    sid    = "AthenaQueryPermissions"
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:GetDataCatalog",
      "athena:GetWorkGroup"
    ]
    resources = [
      "arn:aws:athena:${data.aws_region.current.name}:${local.env_account_id}:workgroup/*",
      "arn:aws:athena:${data.aws_region.current.name}:${local.env_account_id}:datacatalog/*"
    ]
  }

  statement {
    sid    = "S3BucketPerms"
    effect = "Allow"
    actions = [
      "s3:PutObject",
      "s3:GetObject",
      "s3:PutObjectAcl",
      "s3:GetBucketLocation",
      "s3:ListBucket"
    ]
    resources = [
      "${module.s3-logging-bucket.bucket.arn}/gdpr/*",
      module.s3-logging-bucket.bucket.arn,
      "${module.s3-athena-bucket.bucket.arn}/output/*",
      module.s3-athena-bucket.bucket.arn,
      "${module.s3-gdpr-audit-bucket.bucket.arn}/*",
      module.s3-gdpr-audit-bucket.bucket.arn,
      "${module.s3-data-bucket.bucket.arn}/*",
      module.s3-data-bucket.bucket.arn
    ]
  }

  statement {
    sid    = "GetDataAccessAndTagsForLakeFormation"
    effect = "Allow"
    actions = [
      "lakeformation:GetDataAccess",
      "lakeformation:GetResourceLFTags",
    ]
    resources = ["*"]
  }

  statement {
    sid    = "GlueMetadataAccess"
    effect = "Allow"
    actions = [
      "glue:GetTable",
      "glue:GetTables",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:GetPartitions"
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:table/*/*"
    ]
  }
}

resource "aws_iam_role" "gdpr_unstructured_control_lambda_iam_role" {
  count              = local.is-development || local.is-preproduction || local.is-production ? 1 : 0
  name               = "gdpr-unstructured-control-lambda-iam-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "gdpr_unstructured_control_lambda_iam_policy" {
  count  = local.is-test ? 0 : 1
  name   = "gdpr_unstructured_control_lambda_policy"
  policy = data.aws_iam_policy_document.gdpr_unstructured_control_lambda_iam_role_policy_document[0].json
}

resource "aws_iam_role_policy_attachment" "gdpr_unstructured_control_lambda_iam_role_attach" {
  count      = local.is-test ? 0 : 1
  role       = aws_iam_role.gdpr_unstructured_control_lambda_iam_role[0].name
  policy_arn = aws_iam_policy.gdpr_unstructured_control_lambda_iam_policy[0].arn
}

module "share_dbs_with_control_lambda_role" {
  count                    = local.is-test ? 0 : 1
  source                   = "./modules/lakeformation_database_share"
  dbs_to_grant             = toset(concat(local.historic_source_dbs, local.ears_sars_athena_dbs))
  data_bucket_lf_resources = toset([aws_lakeformation_resource.data_bucket.arn])
  role_arn                 = aws_iam_role.gdpr_unstructured_control_lambda_iam_role[0].arn
  db_exists                = true
  de_role_arn              = null
}


# ---------------------------------
# Write EAR/SAR data to SharePoint
# ---------------------------------

data "aws_iam_policy_document" "write_to_sharepoint_iam_role_policy_document" {
  count = local.is-test ? 0 : 1
  statement {
    sid    = "S3BucketPerms"
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:GetBucketLocation",
      "s3:ListBucket"
    ]
    resources = [
      "${module.s3-ears-sars-bucket.bucket.arn}/*",
      module.s3-ears-sars-bucket.bucket.arn,
    ]
  }
}

resource "aws_iam_role" "write_to_sharepoint" {
  count              = local.is-test ? 0 : 1
  name               = "write-to-sharepoint-iam-role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "write_to_sharepoint_iam_policy" {
  count  = local.is-test ? 0 : 1
  name   = "write_to_sharepoint_lambda_policy"
  policy = data.aws_iam_policy_document.write_to_sharepoint_iam_role_policy_document[0].json
}

resource "aws_iam_role_policy_attachment" "write_to_sharepoint_iam_role_attach" {
  count      = local.is-test ? 0 : 1
  role       = aws_iam_role.write_to_sharepoint[0].name
  policy_arn = aws_iam_policy.write_to_sharepoint_iam_policy[0].arn
}

# ---------------------------------
# Trigger CADT iam role
# ---------------------------------

data "aws_iam_policy_document" "cadt_policy_document" {
  statement {
    effect = "Allow"
    actions = [
      "ecs:RunTask"
    ]
    resources = [
      "arn:aws:ecs:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:task-definition/${aws_ecs_task_definition.create_a_derived_table.family}:*"
    ]
  }
  statement {
    effect = "Allow"
    actions = [
      "ecs:DescribeTaskDefinition"
    ]
    resources = ["*"]
  }

  statement {
    effect = "Allow"
    actions = [
      "iam:PassRole"
    ]
    resources = [
      module.ecs_execution_role.arn,
      aws_iam_role.dataapi_cross_role.arn
    ]
    condition {
      test     = "StringLike"
      variable = "iam:PassedToService"
      values   = ["ecs-tasks.amazonaws.com"]
    }
  }
}

resource "aws_iam_policy" "trigger_cadt_iam_policy" {
  name   = "trigger_cadt_lambda_policy"
  policy = data.aws_iam_policy_document.cadt_policy_document.json
}


module "trigger_cadt_iam" {
  source = "terraform-aws-modules/iam/aws//modules/iam-role"

  name = "trigger-cadt-iam-role"
  trust_policy_permissions = {
    LambdaAssume = { actions = [
      "sts:AssumeRole",
      ]
      principals = [{
        type        = "Service"
        identifiers = ["lambda.amazonaws.com"]
    }] }
  }

  policies = {
    custom = aws_iam_policy.trigger_cadt_iam_policy.arn
  }

}



# ---------------------------------
# Poll CADT iam role
# ---------------------------------

data "aws_iam_policy_document" "poll_cadt_policy_document" {
  statement {
    effect = "Allow"
    actions = [
      "ecs:DescribeTasks"
    ]
    resources = [
      "*"
    ]
    condition {
      test     = "ArnEquals"
      variable = "ecs:cluster"
      values   = [aws_ecs_cluster.cadt.arn]
    }
  }
}

resource "aws_iam_policy" "poll_cadt_iam_policy" {
  name   = "poll_cadt_lambda_policy"
  policy = data.aws_iam_policy_document.poll_cadt_policy_document.json
}


module "poll_cadt_iam" {
  source = "terraform-aws-modules/iam/aws//modules/iam-role"

  name = "poll-cadt-iam-role"
  trust_policy_permissions = {
    LambdaAssume = { actions = [
      "sts:AssumeRole",
      ]
      principals = [{
        type        = "Service"
        identifiers = ["lambda.amazonaws.com"]
    }] }
  }

  policies = {
    custom = aws_iam_policy.poll_cadt_iam_policy.arn
  }

}

# ------------------------------------------------------------------------------
# IAM role and policy for the live-feed incident manager Lambda
# ------------------------------------------------------------------------------

resource "aws_iam_role" "live_feed_incident_manager" {
  name               = "live_feed_incident_manager_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "live_feed_incident_manager_policy_document" {
  statement {
    sid    = "ConsumeIncidentEvents"
    effect = "Allow"

    actions = [
      "sqs:ChangeMessageVisibility",
      "sqs:DeleteMessage",
      "sqs:GetQueueAttributes",
      "sqs:GetQueueUrl",
      "sqs:ReceiveMessage",
    ]

    resources = [
      aws_sqs_queue.live_feed_incident_events.arn,
    ]
  }

  statement {
    sid    = "ReadGitHubAppSecret"
    effect = "Allow"

    actions = [
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetSecretValue",
    ]

    resources = [
      module.live_feed_github_app.secret_arn,
    ]
  }

  statement {
    sid    = "ListIncidentEpisodeStateBucket"
    effect = "Allow"

    actions = [
      "s3:ListBucket",
    ]

    resources = [
      module.s3-logging-bucket.bucket.arn,
    ]
  }

  statement {
    sid    = "StoreIncidentEpisodeState"
    effect = "Allow"

    actions = [
      "s3:GetObject",
      "s3:PutObject",
    ]

    resources = [
      "${module.s3-logging-bucket.bucket.arn}/incident-automation/episodes/${local.environment_shorthand}/*"
    ]
  }

  statement {
    sid    = "PublishIncidentNotifications"
    effect = "Allow"

    actions = [
      "sns:Publish",
    ]

    resources = [
      aws_sns_topic.emds_alerts.arn,
      aws_sns_topic.operational_incident_updates.arn,
    ]
  }

  statement {
    sid    = "UseIncidentNotificationKmsKey"
    effect = "Allow"

    actions = [
      "kms:Decrypt",
      "kms:GenerateDataKey*",
    ]

    resources = [
      aws_kms_key.emds_alerts.arn,
    ]
  }
}

resource "aws_iam_policy" "live_feed_incident_manager" {
  name   = "live_feed_incident_manager_lambda_policy"
  policy = data.aws_iam_policy_document.live_feed_incident_manager_policy_document.json
}

resource "aws_iam_role_policy_attachment" "live_feed_incident_manager_attach" {
  role       = aws_iam_role.live_feed_incident_manager.name
  policy_arn = aws_iam_policy.live_feed_incident_manager.arn
}

# ---------------------------------
# Trigger cpr job
# ---------------------------------

module "trigger_cpr_job_iam_role" {
  source = "terraform-aws-modules/iam/aws//modules/iam-role"

  name = "trigger-cpr-job-iam-role"
  trust_policy_permissions = {
    LambdaAssume = { actions = [
      "sts:AssumeRole",
      ]
      principals = [{
        type        = "Service"
        identifiers = ["lambda.amazonaws.com"]
    }] }
  }
}

data "aws_iam_policy_document" "trigger_cpr" {
  statement {
    effect = "Allow"
    actions = [
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetSecretValue",
    ]
    resources = [module.cpr_api_trigger.secret_arn]
  }
}

# ------------------------------------------------------------------------------
# IAM role and policy for the AC readiness health Lambda
# ------------------------------------------------------------------------------

resource "aws_iam_role" "ac_readiness_health" {
  name               = "ac_readiness_health_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "ac_readiness_health_policy_document" {
  statement {
    sid    = "ReadAcReadinessState"
    effect = "Allow"
    actions = [
      "s3:GetObject",
    ]
    resources = [
      "${module.s3-logging-bucket.bucket.arn}/downstream-reconciliation/${local.environment_shorthand}/AC/status/readiness.json",
    ]
  }

  statement {
    sid    = "ListAcReadinessState"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [
      module.s3-logging-bucket.bucket.arn,
    ]

    condition {
      test     = "StringEquals"
      variable = "s3:prefix"
      values = [
        "downstream-reconciliation/${local.environment_shorthand}/AC/status/readiness.json",
      ]
    }
  }
}

resource "aws_iam_policy" "ac_readiness_health" {
  name   = "ac_readiness_health_lambda_policy"
  policy = data.aws_iam_policy_document.ac_readiness_health_policy_document.json
}

resource "aws_iam_role_policy_attachment" "ac_readiness_health_attach" {
  role       = aws_iam_role.ac_readiness_health.name
  policy_arn = aws_iam_policy.ac_readiness_health.arn
}

# ------------------------------------------------------------------------------
# IAM role and policy for the rota personal digest Lambda
# ------------------------------------------------------------------------------

resource "aws_iam_role" "rota_personal_digest" {
  name               = "rota_personal_digest_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "rota_personal_digest_policy_document" {
  statement {
    sid    = "ReadRotaDigestSecrets"
    effect = "Allow"

    actions = [
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetSecretValue",
    ]

    resources = [
      module.live_feed_github_app.secret_arn,
      module.rota_personal_digest_slack.secret_arn,
    ]
  }
}

resource "aws_iam_policy" "rota_personal_digest" {
  name   = "rota_personal_digest_lambda_policy"
  policy = data.aws_iam_policy_document.rota_personal_digest_policy_document.json
}

resource "aws_iam_role_policy_attachment" "rota_personal_digest_attach" {
  role       = aws_iam_role.rota_personal_digest.name
  policy_arn = aws_iam_policy.rota_personal_digest.arn
}

#-----------------------------------------------------------------------------------
# FMS validation reporter IAM
#-----------------------------------------------------------------------------------

data "aws_iam_policy_document" "fms_validation_reporter" {
  statement {
    sid    = "AthenaQueryAccess"
    effect = "Allow"

    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:StopQueryExecution",
      "athena:GetWorkGroup",
    ]

    resources = [
      "arn:aws:athena:${data.aws_region.current.name}:${local.env_account_id}:workgroup/${local.env_account_id}-default",
    ]
  }

  statement {
    sid    = "GlueReadAccess"
    effect = "Allow"

    actions = [
      "glue:GetCatalog",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:GetTable",
      "glue:GetTables",
      "glue:GetPartition",
      "glue:GetPartitions",
    ]

    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/serco_fms${local.db_suffix}",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/serco_fms${local.db_suffix}/*",
    ]
  }

  statement {
    sid    = "LakeFormationReadAccess"
    effect = "Allow"

    actions = [
      "lakeformation:GetDataAccess",
    ]

    resources = ["*"]
  }

  statement {
    sid    = "AthenaResultsBucketAccess"
    effect = "Allow"

    actions = [
      "s3:GetBucketLocation",
      "s3:ListBucket",
    ]

    resources = [
      module.s3-athena-bucket.bucket.arn,
    ]
  }

  statement {
    sid    = "AthenaResultsObjectAccess"
    effect = "Allow"

    actions = [
      "s3:GetObject",
      "s3:PutObject",
    ]

    resources = [
      "${module.s3-athena-bucket.bucket.arn}/*",
    ]
  }

  statement {
    sid    = "FmsValidationAuditBucketLocationAccess"
    effect = "Allow"

    actions = [
      "s3:GetBucketLocation",
    ]

    resources = [
      module.s3-create-a-derived-table-bucket.bucket.arn,
    ]
  }

  statement {
    sid    = "FmsValidationAuditBucketListAccess"
    effect = "Allow"

    actions = [
      "s3:ListBucket",
    ]

    resources = [
      module.s3-create-a-derived-table-bucket.bucket.arn,
    ]
  }

  statement {
    sid    = "FmsValidationAuditObjectReadAccess"
    effect = "Allow"

    actions = [
      "s3:GetObject",
    ]

    resources = [
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/*",
    ]
  }

  statement {
    sid    = "AllowUseOfCadtBucketKmsKey"
    effect = "Allow"

    actions = [
      "kms:Decrypt",
    ]

    resources = [
      "arn:aws:kms:eu-west-2:${local.env_account_id}:key/alias/aws/s3",
    ]
  }

  statement {
    sid    = "AllowPublishToAlertsTopic"
    effect = "Allow"

    actions = [
      "sns:Publish",
    ]

    resources = [
      aws_sns_topic.emds_alerts.arn,
    ]
  }

  statement {
    sid    = "AllowUseOfAlertsKmsKey"
    effect = "Allow"

    actions = [
      "kms:Decrypt",
      "kms:GenerateDataKey",
      "kms:GenerateDataKey*",
    ]

    resources = [
      aws_kms_key.emds_alerts.arn,
    ]
  }

  statement {
    sid    = "DiscoverAthenaResultsBucket"
    effect = "Allow"

    actions = [
      "s3:ListAllMyBuckets",
    ]

    resources = ["*"]
  }
}

resource "aws_iam_role" "fms_validation_reporter" {
  name               = "fms_validation_reporter_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "fms_validation_reporter" {
  name   = "fms_validation_reporter_lambda_policy"
  policy = data.aws_iam_policy_document.fms_validation_reporter.json
}

resource "aws_iam_role_policy_attachment" "fms_validation_reporter" {
  role       = aws_iam_role.fms_validation_reporter.name
  policy_arn = aws_iam_policy.fms_validation_reporter.arn
}


#-----------------------------------------------------------------------------------
# FMS validation reporter scheduler IAM
#-----------------------------------------------------------------------------------

resource "aws_iam_role" "fms_validation_reporter_scheduler" {
  name = "fms_validation_reporter_scheduler_role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Principal = {
          Service = "scheduler.amazonaws.com"
        }

        Action = "sts:AssumeRole"
      }
    ]
  })
}

resource "aws_iam_role_policy" "fms_validation_reporter_scheduler" {
  name = "fms_validation_reporter_scheduler_invoke_policy"
  role = aws_iam_role.fms_validation_reporter_scheduler.id

  policy = jsonencode({
    Version = "2012-10-17"

    Statement = [
      {
        Effect = "Allow"

        Action = [
          "lambda:InvokeFunction",
        ]

        Resource = [
          module.fms_validation_reporter.lambda_function_arn,
        ]
      }
    ]
  })
}

# ------------------------------------------------------------------------------
# Live feed specials remediation
# ------------------------------------------------------------------------------

resource "aws_iam_role" "specials_remediation" {
  name               = "specials_remediation_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "specials_remediation" {
  statement {
    sid    = "AthenaQueryAccess"
    effect = "Allow"

    actions = [
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:GetWorkGroup",
      "athena:StartQueryExecution",
      "athena:StopQueryExecution",
    ]

    resources = [
      aws_athena_workgroup.default.arn,
    ]
  }

  statement {
    sid    = "AthenaCatalogAccess"
    effect = "Allow"

    actions = [
      "athena:GetDataCatalog",
    ]

    resources = [
      "arn:aws:athena:${data.aws_region.current.name}:${local.env_account_id}:datacatalog/AwsDataCatalog",
    ]
  }

  statement {
    sid    = "GlueConsumerTableAccess"
    effect = "Allow"

    actions = [
      "glue:GetCatalog",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:GetPartition",
      "glue:GetPartitions",
      "glue:GetTable",
      "glue:GetTables",
      "glue:UpdateTable",
    ]

    resources = concat(
      [
        "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:catalog",
      ],
      [
        for database in local.specials_remediation_databases :
        "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/${database}"
      ],
      [
        for database in local.specials_remediation_databases :
        "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/${database}/position"
      ],
    )
  }

  statement {
    sid    = "LakeFormationDataAccess"
    effect = "Allow"

    actions = [
      "lakeformation:GetDataAccess",
    ]

    resources = ["*"]
  }

  statement {
    sid    = "AthenaResultsBucketLocation"
    effect = "Allow"

    actions = [
      "s3:GetBucketLocation",
    ]

    resources = [
      module.s3-athena-bucket.bucket.arn,
    ]
  }

  statement {
    sid    = "AthenaResultsListAccess"
    effect = "Allow"

    actions = [
      "s3:ListBucket",
    ]

    resources = [
      module.s3-athena-bucket.bucket.arn,
    ]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"

      values = [
        "output",
        "output/*",
      ]
    }
  }

  statement {
    sid    = "AthenaResultsObjectAccess"
    effect = "Allow"

    actions = [
      "s3:AbortMultipartUpload",
      "s3:GetObject",
      "s3:ListMultipartUploadParts",
      "s3:PutObject",
    ]

    resources = [
      "${module.s3-athena-bucket.bucket.arn}/output/*",
    ]
  }

  statement {
    sid    = "SpecialsRemediationBucketLocation"
    effect = "Allow"

    actions = [
      "s3:GetBucketLocation",
    ]

    resources = [
      module.s3-logging-bucket.bucket.arn,
    ]
  }

  statement {
    sid    = "SpecialsRemediationObjectAccess"
    effect = "Allow"

    actions = [
      "s3:AbortMultipartUpload",
      "s3:GetObject",
      "s3:ListMultipartUploadParts",
      "s3:PutObject",
    ]

    resources = [
      "${module.s3-logging-bucket.bucket.arn}/${local.specials_remediation_prefix}/*",
    ]
  }

  statement {
    sid    = "SpecialsRemediationListAccess"
    effect = "Allow"

    actions = [
      "s3:ListBucket",
    ]

    resources = [
      module.s3-logging-bucket.bucket.arn,
    ]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"

      values = [
        local.specials_remediation_prefix,
        "${local.specials_remediation_prefix}/*",
      ]
    }
  }
}

resource "aws_iam_policy" "specials_remediation" {
  name   = "specials_remediation_lambda_policy"
  policy = data.aws_iam_policy_document.specials_remediation.json
}

resource "aws_iam_role_policy_attachment" "specials_remediation" {
  role       = aws_iam_role.specials_remediation.name
  policy_arn = aws_iam_policy.specials_remediation.arn
}

resource "aws_lakeformation_permissions" "specials_remediation_database_access" {
  for_each = local.specials_remediation_consumers

  principal   = aws_iam_role.specials_remediation.arn
  permissions = ["DESCRIBE"]

  database {
    name = each.value.database
  }
}

resource "aws_lakeformation_permissions" "specials_remediation_table_access" {
  for_each = local.specials_remediation_consumers

  principal = aws_iam_role.specials_remediation.arn

  permissions = [
    "DELETE",
    "DESCRIBE",
    "SELECT",
  ]

  table {
    database_name = each.value.database
    name          = "position"
  }
}

# ------------------------------------------------------------------------------
# Lake Formation permission granter IAM
# ------------------------------------------------------------------------------

data "aws_iam_policy_document" "lake_formation_permission_granter" {
  statement {
    sid    = "ReadGlueCatalogResources"
    effect = "Allow"

    actions = [
      "glue:GetDatabase",
      "glue:GetTable",
    ]

    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/*/*",
    ]
  }

  statement {
    sid    = "ManageLakeFormationPermissions"
    effect = "Allow"

    actions = [
      "lakeformation:GrantPermissions",
      "lakeformation:ListPermissions",
    ]

    resources = ["*"]
  }
}

resource "aws_iam_role" "lake_formation_permission_granter" {
  name               = "lake_formation_permission_granter_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

resource "aws_iam_policy" "lake_formation_permission_granter" {
  name   = "lake_formation_permission_granter_lambda_policy"
  policy = data.aws_iam_policy_document.lake_formation_permission_granter.json
}

resource "aws_iam_role_policy_attachment" "lake_formation_permission_granter" {
  role       = aws_iam_role.lake_formation_permission_granter.name
  policy_arn = aws_iam_policy.lake_formation_permission_granter.arn
}

# ------------------------------------------------------------------------------
# Downstream position reconciliation IAM
# ------------------------------------------------------------------------------

resource "aws_iam_role" "merge_redrive_planner" {
  name               = "merge_redrive_planner_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "merge_redrive_planner_policy_document" {
  statement {
    sid    = "AthenaReconciliationQueries"
    effect = "Allow"

    actions = [
      "athena:GetDataCatalog",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:GetWorkGroup",
      "athena:StartQueryExecution",
      "athena:StopQueryExecution",
    ]

    resources = [
      aws_athena_workgroup.downstream_reconciliation.arn,
      "arn:aws:athena:${data.aws_region.current.name}:${local.env_account_id}:datacatalog/AwsDataCatalog",
    ]
  }

  statement {
    sid    = "GlueReconciliationMetadata"
    effect = "Allow"

    actions = [
      "glue:GetCatalog",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:GetPartition",
      "glue:GetPartitions",
      "glue:GetTable",
      "glue:GetTables",
    ]

    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:catalog",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/allied_mdss${local.db_suffix}",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/staged_mdss${local.dbt_suffix}",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/acquisitive_crime${local.dbt_suffix}",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/data_insights${local.dbt_suffix}",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/allied_mdss${local.db_suffix}/position",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/staged_mdss${local.dbt_suffix}/position",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/acquisitive_crime${local.dbt_suffix}/position",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/acquisitive_crime${local.dbt_suffix}/device_activations",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/data_insights${local.dbt_suffix}/position",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/data_insights${local.dbt_suffix}/device_activations",
    ]
  }

  statement {
    sid       = "LakeFormationReconciliationRead"
    effect    = "Allow"
    actions   = ["lakeformation:GetDataAccess"]
    resources = ["*"]
  }

  statement {
    sid    = "AthenaReconciliationBucket"
    effect = "Allow"

    actions = [
      "s3:GetBucketLocation",
      "s3:ListBucket",
      "s3:ListBucketMultipartUploads",
    ]

    resources = [
      module.s3-athena-bucket.bucket.arn,
    ]
  }

  statement {
    sid    = "AthenaReconciliationResults"
    effect = "Allow"

    actions = [
      "s3:AbortMultipartUpload",
      "s3:DeleteObject",
      "s3:GetObject",
      "s3:ListMultipartUploadParts",
      "s3:PutObject",
    ]

    resources = [
      "${module.s3-athena-bucket.bucket.arn}/output/downstream_reconciliation/*",
    ]
  }

  statement {
    sid     = "PublishReconciliationNotifications"
    effect  = "Allow"
    actions = ["sns:Publish"]

    resources = [
      aws_sns_topic.emds_alerts.arn,
    ]
  }

  statement {
    sid    = "UseReconciliationNotificationKmsKey"
    effect = "Allow"

    actions = [
      "kms:Decrypt",
      "kms:GenerateDataKey*",
    ]

    resources = [
      aws_kms_key.emds_alerts.arn,
    ]
  }

  statement {
    sid    = "ReconciliationStateAccess"
    effect = "Allow"

    actions = [
      "s3:GetObject",
      "s3:PutObject",
    ]

    resources = [
      "${module.s3-logging-bucket.bucket.arn}/downstream-reconciliation/${local.environment_shorthand}/*",
    ]
  }

  statement {
    sid    = "ListReconciliationState"
    effect = "Allow"

    actions = [
      "s3:ListBucket",
    ]

    resources = [
      module.s3-logging-bucket.bucket.arn,
    ]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"

      values = [
        "downstream-reconciliation/${local.environment_shorthand}",
        "downstream-reconciliation/${local.environment_shorthand}/*",
      ]
    }
  }

  statement {
    sid    = "StoreReconciliationApprovalToken"
    effect = "Allow"

    actions = [
      "s3:PutObject",
    ]

    resources = [
      "${module.s3-logging-bucket.bucket.arn}/downstream-reconciliation-approval-tokens/${local.environment_shorthand}/*",
    ]
  }

  statement {
    sid    = "ReconciliationRecoveryControl"
    effect = "Allow"

    actions = [
      "dynamodb:DeleteItem",
      "dynamodb:GetItem",
      "dynamodb:PutItem",
      "dynamodb:UpdateItem",
    ]

    resources = [
      aws_dynamodb_table.downstream_reconciliation_control.arn,
    ]
  }

  statement {
    sid    = "ReadReconciliationExecutions"
    effect = "Allow"

    actions = [
      "states:ListExecutions",
    ]

    resources = [
      module.merge_into_mdss_staged_position.arn,
      module.merge_into_mdss_ac_position.arn,
      module.merge_into_emdi_position.arn,
      module.downstream_reconciliation_audit.arn,
    ]
  }

  statement {
    sid    = "DescribeReconciliationExecutions"
    effect = "Allow"

    actions = [
      "states:DescribeExecution",
    ]

    resources = [
      "${replace(module.merge_into_mdss_staged_position.arn, ":stateMachine:", ":execution:")}:*",
      "${replace(module.merge_into_mdss_ac_position.arn, ":stateMachine:", ":execution:")}:*",
      "${replace(module.merge_into_emdi_position.arn, ":stateMachine:", ":execution:")}:*",
      "${replace(module.downstream_reconciliation_audit.arn, ":stateMachine:", ":execution:")}:*",
    ]
  }

  statement {
    sid    = "StartHistoricalAssuranceAudit"
    effect = "Allow"

    actions = [
      "states:StartExecution",
    ]

    resources = [
      module.downstream_reconciliation_audit.arn,
    ]
  }

  statement {
    sid    = "StartHistoricalRecovery"
    effect = "Allow"

    actions = [
      "states:StartExecution",
    ]

    resources = [
      module.merge_into_mdss_ac_position.arn,
      module.merge_into_emdi_position.arn,
    ]
  }

  statement {
    sid    = "ListCadtRunResults"
    effect = "Allow"

    actions = [
      "s3:ListBucket",
    ]

    resources = [
      module.s3-create-a-derived-table-bucket.bucket.arn,
    ]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"

      values = [
        "em_data_artefacts/${local.environment_shorthand}/run_artifacts/cadet-em-${local.environment_shorthand}/latest/target/run_results*",
      ]
    }
  }

  statement {
    sid    = "ReadCadtRunResults"
    effect = "Allow"

    actions = [
      "s3:GetObject",
    ]

    resources = [
      "${module.s3-create-a-derived-table-bucket.bucket.arn}/em_data_artefacts/${local.environment_shorthand}/run_artifacts/cadet-em-${local.environment_shorthand}/latest/target/run_results*.json",
    ]
  }

  statement {
    sid    = "ReadCadtActivity"
    effect = "Allow"

    actions = [
      "ecs:DescribeTasks",
      "ecs:ListTasks",
    ]

    resources = ["*"]

    condition {
      test     = "ArnEquals"
      variable = "ecs:cluster"
      values   = [aws_ecs_cluster.cadt.arn]
    }
  }
}

resource "aws_iam_policy" "merge_redrive_planner" {
  name   = "merge_redrive_planner_lambda_policy"
  policy = data.aws_iam_policy_document.merge_redrive_planner_policy_document.json
}

resource "aws_iam_role_policy_attachment" "merge_redrive_planner" {
  role       = aws_iam_role.merge_redrive_planner.name
  policy_arn = aws_iam_policy.merge_redrive_planner.arn
}

resource "aws_iam_role" "merge_redrive_approval" {
  name               = "merge_redrive_approval_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "merge_redrive_approval_policy_document" {
  statement {
    sid    = "ReadReconciliationApprovalState"
    effect = "Allow"

    actions = [
      "s3:GetObject",
    ]

    resources = [
      "${module.s3-logging-bucket.bucket.arn}/downstream-reconciliation/${local.environment_shorthand}/*",
    ]
  }

  statement {
    sid    = "ConsumeReconciliationApprovalToken"
    effect = "Allow"

    actions = [
      "s3:DeleteObject",
      "s3:GetObject",
    ]

    resources = [
      "${module.s3-logging-bucket.bucket.arn}/downstream-reconciliation-approval-tokens/${local.environment_shorthand}/*",
    ]
  }

  statement {
    sid       = "CompleteReconciliationApprovalCallback"
    effect    = "Allow"
    actions   = ["states:SendTaskSuccess"]
    resources = ["*"]
  }

  statement {
    sid    = "ReconciliationRecoveryControl"
    effect = "Allow"

    actions = [
      "dynamodb:GetItem",
      "dynamodb:UpdateItem",
    ]

    resources = [
      aws_dynamodb_table.downstream_reconciliation_control.arn,
    ]
  }

  statement {
    sid     = "StartApprovedRollingRecovery"
    effect  = "Allow"
    actions = ["states:StartExecution"]

    resources = [
      module.merge_into_mdss_staged_position.arn,
      module.merge_into_mdss_ac_position.arn,
      module.merge_into_emdi_position.arn,
    ]
  }
}

resource "aws_iam_policy" "merge_redrive_approval" {
  name   = "merge_redrive_approval_lambda_policy"
  policy = data.aws_iam_policy_document.merge_redrive_approval_policy_document.json
}

resource "aws_iam_role_policy_attachment" "merge_redrive_approval" {
  role       = aws_iam_role.merge_redrive_approval.name
  policy_arn = aws_iam_policy.merge_redrive_approval.arn
}

# ------------------------------------------------------------------------------
# Downstream position reconciliation approval access
# ------------------------------------------------------------------------------

data "aws_iam_policy_document" "downstream_reconciliation_chatbot_approval" {
  statement {
    sid    = "InvokeReconciliationApprovalLambda"
    effect = "Allow"

    actions = [
      "lambda:InvokeFunction",
    ]

    resources = [
      module.merge_redrive_approval.lambda_function_arn,
    ]
  }
}

resource "aws_iam_policy" "downstream_reconciliation_chatbot_approval" {
  name = "downstream_reconciliation_chatbot_approval"

  policy = (
    data.aws_iam_policy_document.downstream_reconciliation_chatbot_approval.json
  )
}

data "aws_iam_policy_document" "downstream_reconciliation_approver_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["chatbot.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "downstream_reconciliation_approver" {
  name = "downstream_reconciliation_approver"

  assume_role_policy = (
    data.aws_iam_policy_document.downstream_reconciliation_approver_assume.json
  )
}

resource "aws_iam_role_policy_attachment" "downstream_reconciliation_approver" {
  role       = aws_iam_role.downstream_reconciliation_approver.name
  policy_arn = aws_iam_policy.downstream_reconciliation_chatbot_approval.arn
}

# ------------------------------------------------------------------------------
# IAM role and policy for the rota channel notifier Lambda
# ------------------------------------------------------------------------------

resource "aws_iam_role" "rota_channel_notifier" {
  name               = "rota_channel_notifier_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "rota_channel_notifier_policy_document" {
  statement {
    sid    = "ReadRotaChannelNotifierSecrets"
    effect = "Allow"

    actions = [
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetSecretValue",
    ]

    resources = [
      module.live_feed_github_app.secret_arn,
      module.rota_channel_notifier_slack.secret_arn,
    ]
  }
}

resource "aws_iam_policy" "rota_channel_notifier" {
  name   = "rota_channel_notifier_lambda_policy"
  policy = data.aws_iam_policy_document.rota_channel_notifier_policy_document.json
}

resource "aws_iam_role_policy_attachment" "rota_channel_notifier_attach" {
  role       = aws_iam_role.rota_channel_notifier.name
  policy_arn = aws_iam_policy.rota_channel_notifier.arn
}

# ------------------------------------------------------------------------------
# send_ear_sar_response
# ------------------------------------------------------------------------------

resource "aws_iam_role" "send_ear_sar_response" {
  count              = local.is-test ? 0 : 1
  name               = "send_ear_sar_response_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "send_ear_sar_response_policy_document" {
  count = local.is-test ? 0 : 1
  statement {
    sid    = "ReadGovNotifySecrets"
    effect = "Allow"

    actions = [
      "secretsmanager:DescribeSecret",
      "secretsmanager:GetSecretValue",
    ]

    resources = [
      module.gov_notify_details[0].secret_arn,
    ]
  }
}

resource "aws_iam_policy" "send_ear_sar_response" {
  count  = local.is-test ? 0 : 1
  name   = "send_ear_sar_response_lambda_policy"
  policy = data.aws_iam_policy_document.send_ear_sar_response_policy_document[0].json
}

resource "aws_iam_role_policy_attachment" "send_ear_sar_response_attach" {
  count      = local.is-test ? 0 : 1
  role       = aws_iam_role.send_ear_sar_response[0].name
  policy_arn = aws_iam_policy.send_ear_sar_response[0].arn
}


# ------------------------------------------------------------------------------
# Trigger DLT Iceberg Maintenance
# ------------------------------------------------------------------------------

resource "aws_iam_role" "trigger_dlt_iceberg_maintenance" {
  name               = "trigger-dlt-iceberg-maintenance"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "trigger_dlt_iceberg_maintenance" {
  statement {
    sid       = "DiscoverS3Buckets"
    effect    = "Allow"
    actions   = ["s3:ListAllMyBuckets"]
    resources = ["*"]
  }

  statement {
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetWorkGroup",
    ]
    resources = [aws_athena_workgroup.dlt_iceberg_maintenance.arn]
  }

  statement {
    effect    = "Allow"
    actions   = ["athena:GetDataCatalog"]
    resources = ["arn:aws:athena:${data.aws_region.current.name}:${local.env_account_id}:datacatalog/AwsDataCatalog"]
  }

  statement {
    effect = "Allow"
    actions = [
      "glue:GetDatabase",
      "glue:GetTable",
      "glue:GetPartitions",
      "glue:UpdateTable",
    ]
    resources = concat(
      ["arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:catalog"],
      [for database in local.dlt_iceberg_maintenance_databases : "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/${database}"],
      [for database in local.dlt_iceberg_maintenance_databases : "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/${database}/_dlt_loads"],
    )
  }

  statement {
    effect  = "Allow"
    actions = ["s3:GetBucketLocation"]
    resources = [
      module.s3-create-a-derived-table-bucket.bucket.arn,
      module.s3-athena-bucket.bucket.arn,
    ]
  }

  statement {
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [module.s3-create-a-derived-table-bucket.bucket.arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values = concat(
        tolist(local.dlt_iceberg_maintenance_table_prefixes),
        [for prefix in local.dlt_iceberg_maintenance_table_prefixes : "${prefix}/*"],
      )
    }
  }

  statement {
    effect = "Allow"
    actions = [
      "s3:ListMultipartUploadParts",
      "s3:AbortMultipartUpload",
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
    ]
    resources = [for prefix in local.dlt_iceberg_maintenance_table_prefixes : "${module.s3-create-a-derived-table-bucket.bucket.arn}/${prefix}/*"]
  }

  statement {
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [module.s3-athena-bucket.bucket.arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["output/dlt_iceberg_maintenance", "output/dlt_iceberg_maintenance/*"]
    }
  }

  statement {
    effect = "Allow"
    actions = [
      "s3:ListMultipartUploadParts",
      "s3:AbortMultipartUpload",
      "s3:GetObject",
      "s3:PutObject",
    ]
    resources = ["${module.s3-athena-bucket.bucket.arn}/output/dlt_iceberg_maintenance/*"]
  }

  statement {
    effect    = "Allow"
    actions   = ["lakeformation:GetDataAccess"]
    resources = ["*"]
  }
}

resource "aws_iam_role_policy" "trigger_dlt_iceberg_maintenance" {
  name   = "trigger-dlt-iceberg-maintenance"
  role   = aws_iam_role.trigger_dlt_iceberg_maintenance.id
  policy = data.aws_iam_policy_document.trigger_dlt_iceberg_maintenance.json
}

resource "aws_iam_role" "poll_dlt_iceberg_maintenance" {
  name               = "poll-dlt-iceberg-maintenance"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "poll_dlt_iceberg_maintenance" {
  statement {
    sid       = "DiscoverS3Buckets"
    effect    = "Allow"
    actions   = ["s3:ListAllMyBuckets"]
    resources = ["*"]
  }

  statement {
    effect = "Allow"
    actions = [
      "athena:BatchGetQueryExecution",
      "athena:StopQueryExecution",
    ]
    resources = [aws_athena_workgroup.dlt_iceberg_maintenance.arn]
  }
}

resource "aws_iam_role_policy" "poll_dlt_iceberg_maintenance" {
  name   = "poll-dlt-iceberg-maintenance"
  role   = aws_iam_role.poll_dlt_iceberg_maintenance.id
  policy = data.aws_iam_policy_document.poll_dlt_iceberg_maintenance.json
}

resource "aws_lakeformation_permissions" "dlt_iceberg_maintenance_database_access" {
  for_each = toset(local.dlt_iceberg_maintenance_databases)

  principal   = aws_iam_role.trigger_dlt_iceberg_maintenance.arn
  permissions = ["DESCRIBE"]

  database {
    name = each.value
  }
}

resource "aws_lakeformation_permissions" "dlt_iceberg_maintenance_table_access" {
  for_each = toset(local.dlt_iceberg_maintenance_databases)

  principal   = aws_iam_role.trigger_dlt_iceberg_maintenance.arn
  permissions = ["SELECT", "DESCRIBE", "ALTER", "INSERT", "DELETE"]

  table {
    database_name = each.value
    name          = "_dlt_loads"
  }
}

resource "aws_lakeformation_permissions" "dlt_iceberg_maintenance_data_location" {
  for_each = local.dlt_iceberg_maintenance_table_prefixes

  principal   = aws_iam_role.trigger_dlt_iceberg_maintenance.arn
  permissions = ["DATA_LOCATION_ACCESS"]

  data_location {
    arn = "${aws_lakeformation_resource.data_bucket.arn}/${each.value}"
  }
}

data "aws_iam_policy_document" "dlt_iceberg_maintenance_events_assume" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRole"]

    principals {
      type        = "Service"
      identifiers = ["events.amazonaws.com"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:SourceArn"
      values   = [aws_cloudwatch_event_rule.dlt_iceberg_maintenance.arn]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [data.aws_caller_identity.current.account_id]
    }
  }
}

resource "aws_iam_role" "dlt_iceberg_maintenance_events" {
  name               = "dlt-iceberg-maintenance-events"
  assume_role_policy = data.aws_iam_policy_document.dlt_iceberg_maintenance_events_assume.json
}

data "aws_iam_policy_document" "dlt_iceberg_maintenance_start" {
  statement {
    effect    = "Allow"
    actions   = ["states:StartExecution"]
    resources = [module.dlt_iceberg_maintenance.arn]
  }
}

resource "aws_iam_role_policy" "dlt_iceberg_maintenance_start" {
  name   = "dlt-iceberg-maintenance-start"
  role   = aws_iam_role.dlt_iceberg_maintenance_events.id
  policy = data.aws_iam_policy_document.dlt_iceberg_maintenance_start.json
}

# register athena role

resource "aws_iam_role" "register_athena" {
  count              = 1
  name               = "register_athena_lambda_role"
  assume_role_policy = data.aws_iam_policy_document.lambda_assume_role.json
}

data "aws_iam_policy_document" "register_athena_policy_document" {
  count = 1
  statement {
    sid       = "ListS3Bucket"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [module.s3-raw-formatted-data-bucket.bucket.arn]

  }
  statement {
    sid    = "ReadS3"
    effect = "Allow"
    actions = [
      "s3:GetObject",
    ]
    resources = ["${module.s3-raw-formatted-data-bucket.bucket.arn}/*"]
  }
  statement {
    sid    = "GetDbCatalog"
    effect = "Allow"
    actions = [
      "glue:GetDatabase",
      "glue:GetTable",
      "glue:CreateTable",
      "glue:UpdateTable",
    ]
    resources = ["arn:aws:glue:${data.aws_region.current.region}:${local.env_account_id}:catalog"]
  }
  statement {
    sid    = "GetDbs"
    effect = "Allow"
    actions = [
      "glue:GetDatabase",
      "glue:GetTables",
      "glue:GetTable",
      "glue:CreateTable",
      "glue:UpdateTable",
    ]
    resources = [for db in local.api_integration_databases : db.arn]
  }
  statement {
    sid    = "UpdateGlue"
    effect = "Allow"
    actions = [
      "glue:GetTable",
      "glue:UpdateTable",
      "glue:CreateTable",
    ]
    resources = [for db in local.api_integration_databases : "${replace(db.arn, ":database/", ":table/")}/*"]
  }
}


resource "aws_iam_policy" "register_athena" {
  count  = 1
  name   = "register_athena_policy"
  policy = data.aws_iam_policy_document.register_athena_policy_document[0].json
}

resource "aws_iam_role_policy_attachment" "register_athena" {
  count      = 1
  role       = aws_iam_role.register_athena[0].name
  policy_arn = aws_iam_policy.register_athena[0].arn
}

resource "aws_lakeformation_permissions" "api_int_db_level_perms" {
  for_each    = local.api_integration_databases
  permissions = ["DESCRIBE", "CREATE_TABLE"]
  principal   = aws_iam_role.register_athena[0].arn

  database {
    name = each.value.name
  }
}

resource "aws_lakeformation_permissions" "api_int_table_level_perms" {
  for_each    = local.api_integration_databases
  permissions = ["ALTER", "DESCRIBE"]
  principal   = aws_iam_role.register_athena[0].arn

  table {
    database_name = each.value.name
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "api_int_table_s3_access" {
  principal   = aws_iam_role.register_athena[0].arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = aws_lakeformation_resource.raw_formatted_data_bucket.arn
  }
}


# ------------------------------------------------------------
# trigger_cadt_daily_run
# ------------------------------------------------------------

module "trigger_cadt_daily_run_iam_role" {
 source  = "terraform-aws-modules/iam/aws//modules/iam-role"

  name = "trigger_cadt_daily_run"

  trust_policy_permissions = {
    TrustRoleAndServiceToAssume = {
      actions = [
        "sts:AssumeRole",
      ]
      principals = [{
        type = "Service"
        identifiers = [
          "lambda.amazonaws.com",
        ]
      }]
    }
  }

  policies = {
    trigger_api_gateway = aws_iam_policy.trigger_cadt_daily_run_iam_policy.arn
  }

  tags = local.tags
}

data "aws_iam_policy_document" "trigger_cadt_daily_run_iam_role" {
  source_policy_documents = [
    data.aws_iam_policy_document.cadt_policy_document.json
  ]

  statement {
    effect = "Allow"
    actions = [
      "execute-api:Invoke"
    ]
    resources = [
      "${module.trigger_cadt_api.api_gateway_arn}/*",
      "${aws_api_gateway_rest_api.ops_api.execution_arn}/v1/POST/cadt",
    ]
  }
}


resource "aws_iam_policy" "trigger_cadt_daily_run_iam_policy" {
  name   = "trigger_cadt_daily_run_iam_policy"
  policy = data.aws_iam_policy_document.trigger_cadt_daily_run_iam_role.json
}

# ------------------------------------------
# count_daily_files
# ------------------------------------------

module "count_daily_files_iam_role" {
  source = "terraform-aws-modules/iam/aws//modules/iam-role"

  name = "count_daily_files"

  trust_policy_permissions = {
    AssumeLambda = {
      actions = [
        "sts:AssumeRole",
      ]
      principals = [{
        type        = "Service",
        identifiers = ["lambda.amazonaws.com"]
      }]
    }
  }

  policies = {
    EnvironmentClass = module.environment_permissions_iam_policy.arn
    CountFiles       = module.count_daily_files_iam_policy.arn
  }

  tags = local.tags
}

data "aws_iam_policy_document" "environment_permissions" {
  statement {
    sid       = "ListAccountAlias"
    effect    = "Allow"
    actions   = ["iam:ListAccountAliases"]
    resources = ["*"]
  }
  statement {
    sid       = "ListAllBucket"
    effect    = "Allow"
    actions   = ["s3:ListAllMyBuckets", "s3:GetBucketLocation"]
    resources = ["*"]
  }
}

module "environment_permissions_iam_policy" {
  source = "terraform-aws-modules/iam/aws//modules/iam-policy"

  name_prefix = "environment-policy-"
  path        = "/"
  description = "IAM permissions for the base of the Environment df utils class."

  policy = data.aws_iam_policy_document.environment_permissions.json

  tags = local.tags
}


data "aws_iam_policy_document" "count_daily_files" {
  statement {
    effect = "Allow"
    actions = [
      "s3:ListBucket",
    ]
    resources = [module.s3-data-bucket.bucket.arn, module.s3-raw-formatted-data-bucket.bucket.arn, ]
  }
  statement {
    effect = "Allow"
    actions = [
      "s3:HeadObject",
      "s3:GetObject",
    ]
    resources = ["${module.s3-data-bucket.bucket.arn}/*", "${module.s3-raw-formatted-data-bucket.bucket.arn}/*"]
  }
  statement {
    effect = "Allow"
    actions = [
      "cloudwatch:GetMetricData",
      "cloudwatch:GetMetricStatistics",
      "cloudwatch:ListMetrics",
    ]
    resources = ["*"]
  }
}

module "count_daily_files_iam_policy" {
  source = "terraform-aws-modules/iam/aws//modules/iam-policy"

  name_prefix = "count-daily-files-"
  path        = "/"
  description = "IAM permissions for the base of the Environment df utils class."

  policy = data.aws_iam_policy_document.count_daily_files.json

  tags = local.tags
}

# dq_tables

data "aws_iam_policy_document" "glue_dq_iam_policy" {
statement {
    effect = "Allow"
    actions = [
      "glue:GetDatabases",
      "glue:GetDatabase",
      "glue:GetTables",
      "glue:GetTable",
    ]
    resources = ["arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:catalog"]
  }
  statement {
    effect = "Allow"
    actions = [
      "glue:GetDatabase",
      "glue:GetTables",
      "glue:GetTable",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/derived*",
    ]
  }
  statement {
    effect = "Allow"
    actions = [
      "glue:GetTables",
      "glue:GetTable",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/derived*/data_quality*",
    ]
  }
}

module "send_data_quality_tables_to_serco_iam_policy" {
  source = "terraform-aws-modules/iam/aws//modules/iam-policy"

  name_prefix = "send-dq-glue-"
  path        = "/"
  description = "IAM permissions for the glue resources for DQ table sharing."

  policy = data.aws_iam_policy_document.glue_dq_iam_policy.json

  tags = local.tags
}


module "send_data_quality_tables_to_serco_iam_role" {
  source  = "terraform-aws-modules/iam/aws//modules/iam-role"

  name = "send_data_quality_tables_to_serco"

  trust_policy_permissions = {
    AssumeLambda = {
      actions = [
        "sts:AssumeRole",
      ]
      principals = [{
        type = "Service",
        identifiers = ["lambda.amazonaws.com"]
    }]
    }
  }

  policies = {
    StandardAthena   = aws_iam_policy.standard_athena_access.arn
    EnvironmentClass = module.environment_permissions_iam_policy.arn
    GluePermissions  = module.send_data_quality_tables_to_serco_iam_policy.arn
  }

  tags = local.tags
}


resource "aws_lakeformation_permissions" "dq_lambda_bucket_access" {
  principal   = module.send_data_quality_tables_to_serco_iam_role.arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = aws_lakeformation_resource.data_bucket.arn
  }
}

resource "aws_lakeformation_permissions" "dq_lambda_database_access" {
  principal   = module.send_data_quality_tables_to_serco_iam_role.arn
  permissions = ["DESCRIBE"]
  database {
    name = "derived${local.dbt_suffix}"
  }
}

resource "aws_lakeformation_permissions" "dq_lambda_table_access" {
  principal   = module.send_data_quality_tables_to_serco_iam_role.arn
  permissions = ["SELECT"]
  table {
    database_name = "derived${local.dbt_suffix}"
    name          = "data_quality_device_wearer"
  }
}

