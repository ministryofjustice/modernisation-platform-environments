resource "aws_glue_catalog_database" "publication" {
  count = local.is-development ? 1 : 0

  name        = "dfmoj_ingestion_publication_dev"
  description = "Published HMPPS ingestion baselines for development."
}

locals {
  postgres_publication_runtimes = local.is-development ? {
    sandbox-postgres = {
      schema_name            = "public"
      table_name             = "dms_integration_test"
      profile                = "sandbox"
      glue_database          = aws_glue_catalog_database.publication[0].name
      max_archive_bytes      = local.postgres_history.max_batch_bytes
      operations_kms_key_arn = local.postgres_history.operations_kms_key_arn
    }
  } : {}
}
