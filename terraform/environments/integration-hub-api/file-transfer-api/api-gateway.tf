module "api_gateway" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/apigateway-v2/aws"
  version = "6.1.0"

  name          = local.resource_name_prefix
  protocol_type = "HTTP"
  region        = local.region

  cors_configuration = length(local.api_configuration.cors_allowed_origins) > 0 ? {
    allow_headers  = ["authorization", "content-md5", "content-type"]
    allow_methods  = ["DELETE", "GET", "OPTIONS", "POST"]
    allow_origins  = local.api_configuration.cors_allowed_origins
    expose_headers = ["content-type"]
    max_age        = 300
  } : null

  authorizers = {
    entra = {
      authorizer_type  = "JWT"
      name             = "${local.resource_name_prefix}-entra"
      identity_sources = ["$request.header.Authorization"]
      jwt_configuration = {
        issuer   = "https://login.microsoftonline.com/${local.entra_tenant_id}/v2.0"
        audience = [local.entra_api_audience]
      }
    }
  }
  depends_on = [terraform_data.entra_configuration]

  create_domain_name             = false
  create_routes_and_integrations = false
  create_stage                   = false
  disable_execute_api_endpoint   = false

  tags = local.tags
}

resource "aws_apigatewayv2_integration" "upload_ticket" {
  api_id                 = module.api_gateway.api_id
  integration_type       = "AWS_PROXY"
  integration_uri        = module.lambda_upload_ticket.lambda_function_invoke_arn
  integration_method     = "POST"
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_integration" "api_docs" {
  api_id                 = module.api_gateway.api_id
  integration_type       = "AWS_PROXY"
  integration_uri        = module.lambda_api_docs.lambda_function_invoke_arn
  integration_method     = "POST"
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_integration" "transfer_status" {
  api_id                 = module.api_gateway.api_id
  integration_type       = "AWS_PROXY"
  integration_uri        = module.lambda_transfer_status.lambda_function_invoke_arn
  integration_method     = "POST"
  payload_format_version = "2.0"
}

resource "aws_apigatewayv2_route" "transfer_tickets" {
  api_id             = module.api_gateway.api_id
  route_key          = "POST /transfer-tickets"
  target             = "integrations/${aws_apigatewayv2_integration.upload_ticket.id}"
  authorization_type = "JWT"
  authorizer_id      = module.api_gateway.authorizers["entra"].id
}

resource "aws_apigatewayv2_route" "transfer_ticket_parts" {
  api_id             = module.api_gateway.api_id
  route_key          = "POST /transfer-tickets/{transferTicket}/parts"
  target             = "integrations/${aws_apigatewayv2_integration.upload_ticket.id}"
  authorization_type = "JWT"
  authorizer_id      = module.api_gateway.authorizers["entra"].id
}

resource "aws_apigatewayv2_route" "transfer_ticket_complete" {
  api_id             = module.api_gateway.api_id
  route_key          = "POST /transfer-tickets/{transferTicket}/complete"
  target             = "integrations/${aws_apigatewayv2_integration.upload_ticket.id}"
  authorization_type = "JWT"
  authorizer_id      = module.api_gateway.authorizers["entra"].id
}

resource "aws_apigatewayv2_route" "transfer_ticket_abort" {
  api_id             = module.api_gateway.api_id
  route_key          = "DELETE /transfer-tickets/{transferTicket}"
  target             = "integrations/${aws_apigatewayv2_integration.upload_ticket.id}"
  authorization_type = "JWT"
  authorizer_id      = module.api_gateway.authorizers["entra"].id
}

resource "aws_apigatewayv2_route" "transfer_ticket_status" {
  api_id             = module.api_gateway.api_id
  route_key          = "GET /transfer-tickets/{transferTicket}"
  target             = "integrations/${aws_apigatewayv2_integration.transfer_status.id}"
  authorization_type = "JWT"
  authorizer_id      = module.api_gateway.authorizers["entra"].id
}

resource "aws_apigatewayv2_route" "api_docs" {
  #checkov:skip=CKV_AWS_309:The docs Lambda authenticates documentation requests
  authorization_type = "NONE"
  api_id             = module.api_gateway.api_id
  route_key          = "GET /docs"
  target             = "integrations/${aws_apigatewayv2_integration.api_docs.id}"
}

# API Gateway rejects a literal /docs/ route. Exact GET routes take precedence.
resource "aws_apigatewayv2_route" "api_docs_get_fallback" {
  #checkov:skip=CKV_AWS_309:The docs Lambda authenticates docs requests and rejects unknown paths
  count = local.docs_entra_enabled ? 1 : 0

  authorization_type = "NONE"
  api_id             = module.api_gateway.api_id
  route_key          = "GET /{proxy+}"
  target             = "integrations/${aws_apigatewayv2_integration.api_docs.id}"
}

resource "aws_apigatewayv2_route" "api_openapi_contract" {
  #checkov:skip=CKV_AWS_309:The docs Lambda authenticates documentation requests
  authorization_type = "NONE"
  api_id             = module.api_gateway.api_id
  route_key          = "GET /openapi.yaml"
  target             = "integrations/${aws_apigatewayv2_integration.api_docs.id}"
}

resource "aws_apigatewayv2_stage" "default" {
  api_id      = module.api_gateway.api_id
  name        = "$default"
  auto_deploy = true

  default_route_settings {
    detailed_metrics_enabled = true
    # Omitted limits in this block are sent as zero by the provider, blocking requests.
    throttling_rate_limit  = 10
    throttling_burst_limit = 20
  }

  access_log_settings {
    destination_arn = module.api_access_log_group.cloudwatch_log_group_arn
    format = jsonencode({
      requestId               = "$context.requestId"
      sourceIp                = "$context.identity.sourceIp"
      requestTime             = "$context.requestTime"
      httpMethod              = "$context.httpMethod"
      routeKey                = "$context.routeKey"
      status                  = "$context.status"
      protocol                = "$context.protocol"
      responseLength          = "$context.responseLength"
      responseLatency         = "$context.responseLatency"
      integrationStatus       = "$context.integration.status"
      integrationLatency      = "$context.integration.latency"
      integrationErrorMessage = "$context.integrationErrorMessage"
      authorizerError         = "$context.authorizer.error"
    })
  }

  tags = local.tags
}

resource "aws_apigatewayv2_domain_name" "api" {
  domain_name = local.acm_domains.api

  domain_name_configuration {
    certificate_arn = module.acm_api.acm_certificate_arn
    endpoint_type   = "REGIONAL"
    security_policy = "TLS_1_2"
  }

  tags = local.tags
}

resource "aws_apigatewayv2_api_mapping" "api" {
  api_id      = module.api_gateway.api_id
  domain_name = aws_apigatewayv2_domain_name.api.id
  stage       = aws_apigatewayv2_stage.default.name
}

resource "aws_lambda_permission" "allow_api_gateway_upload_ticket" {
  statement_id  = "AllowExecutionFromApiGatewayUploadTicket"
  action        = "lambda:InvokeFunction"
  function_name = module.lambda_upload_ticket.lambda_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${module.api_gateway.api_execution_arn}/*/*"
}

resource "aws_lambda_permission" "allow_api_gateway_api_docs" {
  statement_id  = "AllowExecutionFromApiGatewayApiDocs"
  action        = "lambda:InvokeFunction"
  function_name = module.lambda_api_docs.lambda_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${module.api_gateway.api_execution_arn}/*/*"
}

resource "aws_lambda_permission" "allow_api_gateway_transfer_status" {
  statement_id  = "AllowExecutionFromApiGatewayTransferStatus"
  action        = "lambda:InvokeFunction"
  function_name = module.lambda_transfer_status.lambda_function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${module.api_gateway.api_execution_arn}/*/*"
}
