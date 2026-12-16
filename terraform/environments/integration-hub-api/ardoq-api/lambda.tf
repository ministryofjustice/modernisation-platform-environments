module "lambda_ardoq_report" {
  count = local.create_service ? 1 : 0

  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/lambda/aws"
  version = "8.8.0"

  function_name                = "${local.application_name}-${local.component_name}-report"
  description                  = "Retrieves Ardoq reports using a consumer-provided Ardoq token"
  handler                      = "lambda_function.lambda_handler"
  runtime                      = "python3.13"
  timeout                      = 15
  memory_size                  = 256
  source_path                  = "${local.bootstrap_code_root}/ardoq-report"
  trigger_on_package_timestamp = false
  ignore_source_code_hash      = true
  environment_variables = {
    ENTRA_TENANT_ID            = local.entra_tenant_id
    ENTRA_API_AUDIENCE         = local.entra_api_audience
    ENTRA_ALLOWED_CLIENT_IDS   = jsonencode(local.entra_allowed_client_ids)
    ENTRA_REQUIRED_ROLE        = local.entra_required_role
    ARDOQ_API_URL              = local.ardoq_api_url
    DOWNSTREAM_TIMEOUT_SECONDS = tostring(local.downstream_timeout_seconds)
    MAXIMUM_RESPONSE_BYTES     = tostring(local.maximum_response_bytes)
  }
  cloudwatch_logs_retention_in_days = 30
  tags                              = local.tags
}
