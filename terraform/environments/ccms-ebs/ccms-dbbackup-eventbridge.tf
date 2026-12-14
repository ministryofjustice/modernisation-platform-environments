resource "aws_cloudwatch_event_rule" "dbbackup_object_created" {
  count = local.environment == "development" ? 1 : 0

  name        = "${local.application_name}-${local.environment}-dbbackup-created"
  description = "Monitor database backup object uploads"

  event_bus_name = "default"

  event_pattern = jsonencode({
    source        = ["aws.s3"]
    "detail-type" = ["Object Created"]

    detail = {
      bucket = {
        name = [module.s3-bucket-dbbackup.bucket.id]
      }

      object = {
        key = [
          { prefix = "EBSDEVDB/backup_files/c-" },
          { prefix = "EBSDEVDB/backup_files/bs_" }
        ]
      }
    }
  })
}
