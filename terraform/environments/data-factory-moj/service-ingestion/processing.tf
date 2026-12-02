locals {
  postgres_history = jsondecode(
    file("${path.module}/raw-history-runtimes.json")
  )["sandbox-postgres"]

  postgres_processing_table = one(local.postgres_history.tables)
  postgres_processing_raw = one([
    for landing in local.postgres_processing_table.landings : landing
    if endswith(landing.prefix, "/sandbox-v3/")
  ])

  postgres_processing_inputs = {
    raw      = local.postgres_processing_raw
    manifest = local.postgres_processing_table.manifest_location
    contract = local.postgres_processing_table.contract_location
  }

  postgres_processing_runtimes = {
    sandbox-postgres = {
      operations_kms_key_arn      = local.postgres_history.operations_kms_key_arn
      max_batch_bytes             = local.postgres_history.max_batch_bytes
      deletion_protection_enabled = true

      input_bucket_owners = {
        for kind, location in local.postgres_processing_inputs :
        kind => location.bucket_owner
      }

      input_locations = {
        for kind, location in local.postgres_processing_inputs :
        kind => {
          bucket_name = location.bucket_name
          prefix      = location.prefix
        }
      }

      input_kms_key_arns = toset(flatten([
        for location in values(local.postgres_processing_inputs) :
        location.kms_key_arns
      ]))

      additional_raw_prefixes = toset([
        for landing in local.postgres_processing_table.landings : landing.prefix
        if landing.bucket_name == local.postgres_processing_raw.bucket_name &&
        landing.prefix != local.postgres_processing_raw.prefix
      ])

      output = {
        bucket_name  = local.postgres_history.history_bucket.bucket_name
        bucket_owner = local.postgres_history.history_bucket.bucket_owner
        prefix       = "processing/development/sandbox-postgres/"
      }

      output_kms_key_arn = local.postgres_history.history_bucket.kms_key_arn
    }
  }
}
