module "lambda_ardoq_report" {
  count = local.create_service ? 1 : 0

  source = "git::https://github.com/terraform-aws-modules/terraform-aws-lambda.git?ref=b842374147fc07731d79028517223e9e0cbaab6d" # v8.8.0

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
