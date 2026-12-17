output "namespace" {
  description = "Namespace containing the Coraza validator."
  value       = var.namespace
}

output "deployment_name" {
  description = "Name of the validator Deployment."
  value       = var.name
}

output "service_name" {
  description = "Name of the validator Service."
  value       = var.name
}

output "service_dns_name" {
  description = "Internal DNS name used by the API server."
  value       = local.service_dns_name
}

output "webhook_configuration_name" {
  description = "Name of the registered webhook, when enabled."
  value       = var.webhook_enabled ? var.name : null
}

output "tls_secret_name" {
  description = "Name of the webhook serving certificate Secret."
  value       = local.tls_secret_name
}