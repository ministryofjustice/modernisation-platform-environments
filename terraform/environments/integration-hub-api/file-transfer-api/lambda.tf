module "lambda_upload_ticket" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/lambda/aws"
  version = "8.13.4"

  function_name                = "${local.resource_name_prefix}-upload-ticket"
  role_name                    = "${local.resource_name_prefix}-upload-ticket"
  description                  = "Generates presigned S3 upload URLs for managed file transfer clients"
  handler                      = "lambda_function.lambda_handler"
  runtime                      = "python3.12"
  source_path                  = "${local.bootstrap_code_root}/request-upload-ticket"
  trigger_on_package_timestamp = false
  ignore_source_code_hash      = true

  environment_variables = {
    ENTRA_TENANT_ID                   = local.entra_tenant_id
    ENTRA_API_AUDIENCE                = local.entra_api_audience
    ENTRA_APPLICATION_CLIENTS         = jsonencode(local.entra_application_clients)
    MAX_PRESIGNED_URL_EXPIRY_SECONDS  = tostring(local.api_configuration.max_presigned_url_expiry_seconds)
    MULTIPART_DEFAULT_PART_SIZE_BYTES = tostring(local.multipart_configuration.multipart_default_part_size_bytes)
    MULTIPART_INITIAL_PRESIGN_PARTS   = tostring(local.multipart_configuration.multipart_initial_presign_parts)
    MULTIPART_MAX_PARTS               = tostring(local.multipart_configuration.multipart_max_parts)
    MULTIPART_SESSIONS_TABLE          = module.dynamodb_multipart_uploads.dynamodb_table_id
    PRESIGNED_URL_EXPIRY_SECONDS      = tostring(local.api_configuration.presigned_url_expiry_seconds)
    SINGLE_PUT_LIMIT_BYTES            = tostring(local.multipart_configuration.single_put_limit_bytes)
    TRANSFER_CLIENTS_TABLE            = module.dynamodb_transfer_clients.dynamodb_table_id
    UPLOAD_BUCKET_KMS_KEY_ARN         = local.upload_bucket.kms_key_arn
    UPLOAD_BUCKET_NAME                = local.upload_bucket.name
  }

  attach_policy_statements = true
  policy_statements = {
    transfer_client_table_read = {
      effect    = "Allow"
      actions   = ["dynamodb:GetItem"]
      resources = [module.dynamodb_transfer_clients.dynamodb_table_arn]
    }
    multipart_session_table_access = {
      effect = "Allow"
      actions = [
        "dynamodb:DeleteItem",
        "dynamodb:GetItem",
        "dynamodb:PutItem",
        "dynamodb:UpdateItem",
      ]
      resources = [module.dynamodb_multipart_uploads.dynamodb_table_arn]
    }
    upload_bucket_write = {
      effect = "Allow"
      actions = [
        "s3:AbortMultipartUpload",
        "s3:ListMultipartUploadParts",
        "s3:PutObject",
      ]
      resources = [for client_id, client in local.transfer_clients : "${local.upload_bucket.arn}/${trim(coalesce(client.key_prefix, client_id), "/")}/*" if client.enabled]
    }
    upload_bucket_kms_access = {
      effect = "Allow"
      actions = [
        "kms:Decrypt",
        "kms:DescribeKey",
        "kms:Encrypt",
        "kms:GenerateDataKey*",
      ]
      resources = [local.upload_bucket.kms_key_arn]
    }
  }

  cloudwatch_logs_retention_in_days = 30
  tags                              = local.tags
}

module "lambda_api_authorizer" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/lambda/aws"
  version = "8.13.4"

  function_name                = "${local.resource_name_prefix}-authorizer"
  description                  = "Authenticates and authorises MFT API callers"
  handler                      = "lambda_function.lambda_handler"
  runtime                      = "python3.12"
  source_path                  = "${local.bootstrap_code_root}/request-authorizer"
  trigger_on_package_timestamp = false

  # Retained as a deny-only function during cutover; no gateway route invokes it.
  # Restore the bootstrap handler to replace any previously deployed legacy code.
  ignore_source_code_hash = false

  cloudwatch_logs_retention_in_days = 30
  tags                              = local.tags
}

module "lambda_api_docs" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/lambda/aws"
  version = "8.13.4"

  function_name                = "${local.resource_name_prefix}-docs"
  description                  = "Serves the protected Swagger UI and OpenAPI contract for the MFT API"
  handler                      = "lambda_function.lambda_handler"
  runtime                      = "python3.12"
  source_path                  = "${local.bootstrap_code_root}/request-docs"
  trigger_on_package_timestamp = false
  ignore_source_code_hash      = true
  # Allow for sequential Microsoft discovery, token and signing-key requests.
  timeout = local.docs_entra_enabled ? 25 : 3
  environment_variables = local.docs_entra_enabled ? tomap({
    DOCS_ENTRA_TENANT_ID    = local.entra_tenant_id
    DOCS_ENTRA_CLIENT_ID    = local.application_configuration.entra.docs_client_id
    DOCS_ENTRA_REDIRECT_URI = "https://${local.acm_domains.api}/docs"
    DOCS_ENTRA_SECRET_ID    = aws_secretsmanager_secret.api_docs_entra[0].arn
    }) : tomap({
    DOCS_BASIC_AUTH_SECRET_ID = module.api_docs_basic_auth_secret.secret_name
  })

  attach_policy_statements = true
  policy_statements = {
    docs_auth_secret_read = {
      effect    = "Allow"
      actions   = ["secretsmanager:GetSecretValue"]
      resources = concat([module.api_docs_basic_auth_secret.secret_arn], aws_secretsmanager_secret.api_docs_entra[*].arn)
    }
  }

  cloudwatch_logs_retention_in_days = 30
  tags                              = local.tags
}