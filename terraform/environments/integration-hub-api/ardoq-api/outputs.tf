output "ardoq_report_endpoint" {
  description = "Client-facing Ardoq report endpoint"
  value       = local.create_service ? "${local.benefit_checker_api_remote_state.benefit_checker_api_endpoint}/v1/ardoq/reports" : null
}

output "ardoq_report_function_name" {
  description = "Ardoq report Lambda function deployed by the application repository"
  value       = local.create_service ? module.lambda_ardoq_report[0].lambda_function_name : null
}

output "app_deploy_role_arn" {
  description = "GitHub Actions role for scoped Ardoq application deployment"
  value       = local.create_service ? aws_iam_role.app_deploy[0].arn : null
}
