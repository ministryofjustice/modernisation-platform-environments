locals {
  create_service                   = local.is-development
  account_configuration            = local.application_data.accounts[local.environment]
  entra_configuration              = local.account_configuration.entra
  entra_tenant_id                  = local.create_service ? local.entra_configuration.tenant_id : null
  entra_issuer                     = local.create_service ? "https://login.microsoftonline.com/${local.entra_configuration.tenant_id}/v2.0" : null
  entra_api_audience               = local.create_service ? local.entra_configuration.api_audience : null
  entra_allowed_client_ids         = local.create_service ? local.entra_configuration.allowed_client_ids : []
  entra_required_role              = local.create_service ? local.entra_configuration.required_role : null
  api_configuration                = local.account_configuration.api_configuration
  ardoq_api_url                    = local.create_service ? local.api_configuration.ardoq_api_url : null
  downstream_timeout_seconds       = local.create_service ? local.api_configuration.downstream_timeout_seconds : null
  maximum_response_bytes           = local.create_service ? local.api_configuration.maximum_response_bytes : null
  bootstrap_code_root              = "${path.module}/bootstrap-lambdas"
  benefit_checker_api_remote_state = data.terraform_remote_state.benefit_checker_api.outputs
}
