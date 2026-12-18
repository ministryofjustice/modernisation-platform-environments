output "smtp_credentials_secret_arn" {
  value = aws_secretsmanager_secret.pwm_smtp.arn
}