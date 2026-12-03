module "configured_ingestion" {
  count = local.is-development ? 1 : 0

  source = "git::https://github.com/ministryofjustice/terraform-aws-moj-data-factory-modules.git//modules/database-migration-service/modules/configured-ingestion?ref=9f5e272e1a2d2adc5cf0f8a3a0918634fe8f0d19"

  name_prefix = "dfmoj-ingestion"

  raw_batch_handoffs = local.is-development ? jsondecode(
    file("${path.module}/raw-batch-handoffs.json")
  ) : {}

  raw_history_runtimes = local.is-development ? jsondecode(
    file("${path.module}/raw-history-runtimes.json")
  ) : {}

  processing_runtimes       = local.is-development ? local.postgres_processing_runtimes : {}
  publication_runtimes      = local.postgres_publication_runtimes
  batch_controller_services = local.is-development ? ["sandbox-postgres"] : []

  retained_processing_receiver_versions = {
    sandbox-postgres = ["1"]
  }


  compiled_artifacts = try(var.deployment.compiled_artifacts, {})
  contract_catalogs  = try(var.deployment.contract_catalogs, {})
  contract_runtimes  = try(var.deployment.contract_runtimes, {})
  runtime_settings   = try(var.deployment.runtime_settings, {})

  artifact             = try(var.deployment.artifact, null)
  registry             = try(var.deployment.registry, null)
  registry_kms_key_arn = "arn:aws:kms:eu-west-2:110695445580:key/a1d0c432-5563-4b74-b463-bd0f4458fdd8"

  replication_capacities = try(var.deployment.replication_capacities, {})
  capacity_assignments   = try(var.deployment.capacity_assignments, {})

  log_retention_days = 30
  tags               = local.tags
}
