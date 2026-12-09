output "grant_iam_role_arn" {
  description = "ARN for Grant Location IAM Role"
  value       = aws_iam_role.s3.arn
}

output "transfer_iam_role_arn" {
  description = "ARN for Transfer IAM Role"
  value       = aws_iam_role.transfer.arn
}

output "grant_location" {
  description = "id of grant location"
  value       = aws_s3control_access_grants_location.this.access_grants_location_id
}