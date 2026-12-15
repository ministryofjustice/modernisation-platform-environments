locals {
  entra_configuration              = try(local.application_data.accounts[local.environment].entra, {})
  entra_tenant_id                  = try(local.entra_configuration.tenant_id, "")
  entra_api_audience               = try(local.entra_configuration.api_audience, "")
  entra_allowed_client_ids         = try(local.entra_configuration.allowed_client_ids, [])
  entra_required_role              = try(local.entra_configuration.required_role, "")
  api_configuration                = try(local.application_data.accounts[local.environment].api_configuration, {})
  ardoq_api_url                    = try(local.api_configuration.ardoq_api_url, "")
  downstream_timeout_seconds       = try(local.api_configuration.downstream_timeout_seconds, 5)
  maximum_response_bytes           = try(local.api_configuration.maximum_response_bytes, 5242880)
  create_service                   = local.is-development
  bootstrap_code_root              = "${path.module}/bootstrap-lambdas"
  benefit_checker_api_remote_state = data.terraform_remote_state.benefit_checker_api.outputs
}
