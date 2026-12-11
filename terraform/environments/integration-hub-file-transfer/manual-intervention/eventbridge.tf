data "aws_cloudwatch_event_bus" "file_transfer" {
  name = local.application_name
}

module "eventbridge_manual_intervention" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/eventbridge/aws"
  version = "4.4.1"

  bus_name                   = data.aws_cloudwatch_event_bus.file_transfer.name
  create_bus                 = false
  create_log_delivery        = false
  create_log_delivery_source = false
  append_rule_postfix        = false
  create_role                = false

  rules = {
    "manual-intervention-investigation" = {
      description = "Route investigation FileRouted.v1 events to manual intervention emission"
      event_pattern = jsonencode({
        account       = [data.aws_caller_identity.current.account_id]
        source        = ["uk.gov.justice.service.managed-file-transfer"]
        "detail-type" = ["FileRouted.v1"]
        detail = {
          data = {
            route = ["investigation"]
          }
        }
      })
    }
    "manual-intervention-action-failed" = {
      description = "Route failed FileActionExecutionCompleted.v1 events to manual intervention emission"
      event_pattern = jsonencode({
        account       = [data.aws_caller_identity.current.account_id]
        source        = ["uk.gov.justice.service.managed-file-transfer"]
        "detail-type" = ["FileActionExecutionCompleted.v1"]
        detail = {
          data = {
            status = ["failed"]
          }
        }
      })
    }
    "manual-intervention-notify" = {
      description = "Route FileManualInterventionRequired.v1 events to batched operator notification"
      event_pattern = jsonencode({
        account       = [data.aws_caller_identity.current.account_id]
        source        = ["uk.gov.justice.service.managed-file-transfer"]
        "detail-type" = ["FileManualInterventionRequired.v1"]
      })
    }
  }

  targets = {
    "manual-intervention-investigation" = [{
      name            = "manual-intervention-investigation"
      arn             = module.sns_ingest.topic_arn
      dead_letter_arn = module.sqs_ingest_eventbridge_dlq.queue_arn
      retry_policy = {
        maximum_event_age_in_seconds = 21600
        maximum_retry_attempts       = 185
      }
    }]
    "manual-intervention-action-failed" = [{
      name            = "manual-intervention-action-failed"
      arn             = module.sns_ingest.topic_arn
      dead_letter_arn = module.sqs_ingest_eventbridge_dlq.queue_arn
      retry_policy = {
        maximum_event_age_in_seconds = 21600
        maximum_retry_attempts       = 185
      }
    }]
    "manual-intervention-notify" = [{
      name            = "manual-intervention-notify"
      arn             = module.sns_notify.topic_arn
      dead_letter_arn = module.sqs_notify_eventbridge_dlq.queue_arn
      retry_policy = {
        maximum_event_age_in_seconds = 21600
        maximum_retry_attempts       = 185
      }
    }]
  }

  tags = local.tags
}
