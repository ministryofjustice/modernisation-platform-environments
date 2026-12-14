output "publication_runtimes" {
  description = "Development Publication receivers and published component targets."
  sensitive   = true

  value = local.is-development ? (
    module.configured_ingestion[0].publication_runtimes
  ) : null
}
