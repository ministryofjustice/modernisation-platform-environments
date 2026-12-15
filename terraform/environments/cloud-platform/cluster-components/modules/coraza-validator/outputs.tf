output "namespace" {
  description = "Namespace containing the Coraza validator."
  value       = var.namespace
}

output "deployment_name" {
  description = "Name of the Coraza validator Deployment."
  value       = var.name
}

output "service_name" {
  description = "Name of the Coraza validator Service."
  value       = var.name
}

output "service_dns_name" {
  description = "Internal DNS name used by the Kubernetes API server."
  value       = local.service_dns_name
}

output "webhook_configuration_name" {
  description = "Name of the registered admission webhook, when enabled."
  value       = var.webhook_enabled ? var.name : null
}

output "tls_secret_name" {
  description = "Name of the Secret containing the webhook serving certificate."
  value       = local.tls_secret_name
}