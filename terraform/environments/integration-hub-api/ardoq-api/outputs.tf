output "ardoq_report_endpoint" {
  description = "Client-facing Ardoq report endpoint"
  value       = try("${local.benefit_checker_api_remote_state.benefit_checker_api_endpoint}/v1/ardoq/reports", null)
}

output "ardoq_report_function_name" {
  description = "Ardoq report Lambda function deployed by the application repository"
  value       = try(module.lambda_ardoq_report[0].lambda_function_name, null)
}

output "app_deploy_role_arn" {
  description = "GitHub Actions role for scoped Ardoq application deployment"
  value       = try(aws_iam_role.app_deploy[0].arn, null)
}
