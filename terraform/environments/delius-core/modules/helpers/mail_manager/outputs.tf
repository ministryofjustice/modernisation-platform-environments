output "smtp_credentials_secret_arn" {
  value = aws_secretsmanager_secret.pwm_smtp.arn
}

output "dns_name" {
  value = aws_route53_record.pwm_mail_manager.name
}