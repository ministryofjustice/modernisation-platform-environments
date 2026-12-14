output "batch_controllers" {
  description = "Development batch controller Lambda versions by service."
  sensitive   = true

  value = local.is-development ? (
    module.configured_ingestion[0].batch_controllers
  ) : null
}
