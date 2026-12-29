module "sqs_status_projector_dlq" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/sqs/aws"
  version = "5.2.2"

  name            = "${local.resource_name_prefix}-status-projector-dlq"
  use_name_prefix = false

  kms_master_key_id          = module.kms_transfer_status.key_arn
  message_retention_seconds  = 1209600
  visibility_timeout_seconds = 180
  receive_wait_time_seconds  = 20

  create_dlq          = false
  create_queue_policy = true
  queue_policy_statements = {
    eventbridge = {
      sid     = "AllowEventBridgeSendMessage"
      actions = ["sqs:SendMessage"]

      principals = [
        {
          type        = "Service"
          identifiers = ["events.amazonaws.com"]
        }
      ]

      condition = [
        {
          test     = "ArnEquals"
          variable = "aws:SourceArn"
          values = [
            module.eventbridge_status_bus.eventbridge_rule_arns["mft-lifecycle-events"],
          ]
        }
      ]
    }
  }

  tags = local.tags
}
