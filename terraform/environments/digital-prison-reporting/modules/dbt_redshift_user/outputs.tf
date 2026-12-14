output "username" {
  description = "Redshift username"
  value       = var.username
}

output "user_key" {
  description = "Stable key used in resource names"
  value       = var.user_key
}

output "secret_arn" {
  description = "Secrets Manager ARN for this user's connect details"
  value       = aws_secretsmanager_secret.this.arn
}

output "secret_name" {
  description = "Secrets Manager name for this user's connect details"
  value       = aws_secretsmanager_secret.this.name
}

output "source_schemas" {
  description = "Schemas this user can read"
  value       = var.source_schemas
}

output "github_role_name" {
  description = "IAM role name for GitHub Actions to assume (null if create_github_role is false)"
  value       = try(aws_iam_role.github[0].name, null)
}

output "github_role_arn" {
  description = "IAM role ARN for GitHub Actions to assume (null if create_github_role is false)"
  value       = try(aws_iam_role.github[0].arn, null)
}
