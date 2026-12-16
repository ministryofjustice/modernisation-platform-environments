data "terraform_remote_state" "benefit_checker_api" {
  backend   = "s3"
  workspace = terraform.workspace

  config = {
    bucket               = "modernisation-platform-terraform-state"
    key                  = "terraform.tfstate"
    region               = "eu-west-2"
    workspace_key_prefix = "environments/members/integration-hub-api/benefit-checker-api"
  }
}

resource "aws_apigatewayv2_integration" "ardoq_report" {
  count = local.create_service ? 1 : 0

  api_id                 = local.benefit_checker_api_remote_state.http_api_id
  integration_type       = "AWS_PROXY"
  integration_uri        = module.lambda_ardoq_report[0].lambda_function_invoke_arn
  integration_method     = "POST"
  payload_format_version = "2.0"
  timeout_milliseconds   = 10000
}

resource "aws_apigatewayv2_authorizer" "entra" {
  count = local.create_service ? 1 : 0

  api_id           = local.benefit_checker_api_remote_state.http_api_id
  authorizer_type  = "JWT"
  name             = "${local.application_name}-${local.component_name}-entra"
  identity_sources = ["$request.header.Authorization"]
  jwt_configuration {
    audience = [local.entra_api_audience]
    issuer   = local.entra_issuer
  }
  lifecycle {
    precondition {
      condition = (
        can(regex("^[0-9a-fA-F-]{36}$", local.entra_tenant_id)) &&
        can(regex("^[0-9a-fA-F-]{36}$", local.entra_api_audience)) &&
        length(local.entra_allowed_client_ids) > 0 &&
        alltrue([for id in local.entra_allowed_client_ids : can(regex("^[0-9a-fA-F-]{36}$", id))]) &&
        local.entra_required_role == "IH.Ardoq.Access"
      )
      error_message = "Configure the Ardoq gateway audience, required role and approved consumer client IDs before applying."
    }
  }
}

resource "aws_apigatewayv2_route" "ardoq_report" {
  count = local.create_service ? 1 : 0

  api_id             = local.benefit_checker_api_remote_state.http_api_id
  route_key          = "POST /v1/ardoq/reports"
  target             = "integrations/${aws_apigatewayv2_integration.ardoq_report[0].id}"
  authorization_type = "JWT"
  authorizer_id      = aws_apigatewayv2_authorizer.entra[0].id
}

resource "aws_lambda_permission" "api_gateway" {
  count = local.create_service ? 1 : 0

  statement_id  = "AllowArdoqReportExecutionFromApiGateway"
  action        = "lambda:InvokeFunction"
  function_name = module.lambda_ardoq_report[0].lambda_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${local.benefit_checker_api_remote_state.http_api_execution_arn}/*/POST/v1/ardoq/reports"
}
