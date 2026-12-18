output "smtp_credentials_secret_arn" {
  value = aws_secretsmanager_secret.pwm_smtp.arn
}

output "dns_name" {
  value = aws_vpc_endpoint.pwm_mail_manager.dns_entry[0].dns_name
}