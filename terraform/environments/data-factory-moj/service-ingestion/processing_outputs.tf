output "processing_runtimes" {
  description = "Development Processing receivers and published component targets."
  sensitive   = true

  value = local.is-development ? (
    module.configured_ingestion[0].processing_runtimes
  ) : null
}
