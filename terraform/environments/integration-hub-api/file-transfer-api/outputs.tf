output "transfer_ticket_api_endpoint" {
  description = "Custom HTTPS endpoint for issuing managed file transfer upload tickets"
  value       = "https://${local.acm_domains.api}"
}

output "transfer_ticket_api_execute_api_endpoint" {
  description = "AWS-generated API Gateway endpoint, retained as a migration fallback"
  value       = module.api_gateway.api_endpoint
}

output "transfer_ticket_api_docs_url" {
  description = "Protected Swagger UI for the managed file transfer API"
  value       = "https://${local.acm_domains.api}/docs"
}

output "transfer_ticket_openapi_url" {
  description = "Protected OpenAPI contract URL for the managed file transfer API"
  value       = "https://${local.acm_domains.api}/openapi.yaml"
}

output "transfer_ticket_api_docs_basic_auth_secret_name" {
  description = "Secrets Manager secret name for the Swagger UI basic auth credentials"
  value       = module.api_docs_basic_auth_secret.secret_name
}

output "transfer_clients_table_name" {
  description = "DynamoDB table containing upload client configuration"
  value       = module.dynamodb_transfer_clients.dynamodb_table_id
}

output "auth_roles_table_name" {
  description = "DynamoDB table containing API authorisation roles"
  value       = module.dynamodb_auth_roles.dynamodb_table_id
}

output "auth_principals_table_name" {
  description = "DynamoDB table containing API authentication principals"
  value       = module.dynamodb_auth_principals.dynamodb_table_id
}

output "multipart_uploads_table_name" {
  description = "DynamoDB table containing multipart upload sessions"
  value       = module.dynamodb_multipart_uploads.dynamodb_table_id
}

output "transfer_status_table_name" {
  description = "DynamoDB table containing projected file transfer status records"
  value       = module.dynamodb_transfer_status.dynamodb_table_id
}

output "lambda_function_names" {
  description = "Lambda function names for the app-owned deployment workflow"
  value = {
    api_docs         = module.lambda_api_docs.lambda_function_name
    authorizer       = module.lambda_api_authorizer.lambda_function_name
    status_projector = module.lambda_status_projector.lambda_function_name
    transfer_status  = module.lambda_transfer_status.lambda_function_name
    upload_ticket    = module.lambda_upload_ticket.lambda_function_name
  }
}

output "status_event_bus_arn" {
  description = "EventBridge bus ARN receiving cross-account MFT lifecycle events for status projection"
  value       = module.eventbridge_status_bus.eventbridge_bus_arn
}

output "status_projector_dlq_arn" {
  description = "SQS dead-letter queue ARN for failed transfer status projection events"
  value       = module.sqs_status_projector_dlq.queue_arn
}

output "app_deploy_role_arn" {
  description = "IAM role ARN for the companion repository GitHub Actions deployment workflow"
  value       = module.app_deploy.arn
}

output "observability_dashboard_name" {
  description = "CloudWatch dashboard name for API platform operational monitoring"
  value       = aws_cloudwatch_dashboard.api_platform.dashboard_name
}

output "observability_high_priority_topic_arn" {
  description = "SNS topic ARN for high priority API platform alarms"
  value       = local.alarm_topic_arns.high_priority
}

output "observability_low_priority_topic_arn" {
  description = "SNS topic ARN for low priority API platform alarms"
  value       = local.alarm_topic_arns.low_priority
}

output "user_auth_secret_names" {
  description = "HTTPS upload credential secret names keyed by username"
  value       = { for username, secret in module.api_user_credentials_secret : username => secret.secret_name }
}

output "system_auth_secret_names" {
  description = "Bearer token secret names keyed by system principal"
  value       = { for principal, secret in module.api_system_bearer_token_secret : principal => secret.secret_name }
}
output "operations_verification" {
  description = "Account and resources used by the operations runbook"
  value = {
    account_id          = local.account_id
    region              = local.region
    api_id              = module.api_gateway.api_id
    session_table       = module.dynamodb_multipart_uploads.dynamodb_table_id
    high_priority_topic = local.alarm_topic_arns.high_priority
    low_priority_topic  = local.alarm_topic_arns.low_priority
  }
}
