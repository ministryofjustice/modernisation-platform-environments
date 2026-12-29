module "eventbridge_status_bus" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/eventbridge/aws"
  version = "4.4.1"

  bus_name            = "${local.resource_name_prefix}-status"
  append_rule_postfix = false
  create_role         = false

  rules = {
    "mft-lifecycle-events" = {
      description = "Project canonical MFT lifecycle events into the transfer status table"
      event_pattern = jsonencode({
        account = [local.mft_account_id]
        source  = ["uk.gov.justice.service.managed-file-transfer"]
        "detail-type" = [
          "FileReceived.v1",
          "FileStagedForScanning.v1",
          "FileScanResultRecorded.v1",
          "FileRouted.v1",
          "FileActionExecutionRequested.v1",
          "FileActionExecutionCompleted.v1",
          "FileManualInterventionRequired.v1",
        ]
      })
    }
  }

  targets = {
    "mft-lifecycle-events" = [
      {
        name            = "status-projector"
        arn             = module.lambda_status_projector.lambda_function_arn
        dead_letter_arn = module.sqs_status_projector_dlq.queue_arn
        retry_policy = {
          maximum_event_age_in_seconds = 21600
          maximum_retry_attempts       = 185
        }
      }
    ]
  }

  tags = local.tags
}

data "aws_iam_policy_document" "allow_mft_status_events" {
  statement {
    sid       = "AllowMftCrossAccountPutEvents"
    effect    = "Allow"
    actions   = ["events:PutEvents"]
    resources = [module.eventbridge_status_bus.eventbridge_bus_arn]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.mft_account_id}:root"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = [local.mft_status_forwarder_role_arn]
    }
  }
}

resource "aws_cloudwatch_event_bus_policy" "allow_mft_status_events" {
  event_bus_name = module.eventbridge_status_bus.eventbridge_bus_name
  policy         = data.aws_iam_policy_document.allow_mft_status_events.json
}

resource "aws_lambda_permission" "allow_eventbridge_status_projector" {
  statement_id  = "AllowExecutionFromEventBridgeStatusBus"
  action        = "lambda:InvokeFunction"
  function_name = module.lambda_status_projector.lambda_function_name
  principal     = "events.amazonaws.com"
  source_arn    = module.eventbridge_status_bus.eventbridge_rule_arns["mft-lifecycle-events"]
}
