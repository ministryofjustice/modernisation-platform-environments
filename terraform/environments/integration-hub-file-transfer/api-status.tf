module "iam_role_eventbridge_api_status" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/iam/aws//modules/iam-role"
  version = "6.11.3"

  create          = local.api_upload_enabled
  use_name_prefix = false
  name            = "${local.application_name}-eventbridge-api-status"
  description     = "Allows EventBridge to forward canonical MFT lifecycle events to the File Transfer API status bus"

  trust_policy_permissions = {
    AllowEventBridgeAssumeRole = {
      effect  = "Allow"
      actions = ["sts:AssumeRole"]
      principals = [{
        type        = "Service"
        identifiers = ["events.amazonaws.com"]
      }]
      condition = [{
        test     = "StringEquals"
        variable = "aws:SourceAccount"
        values   = [data.aws_caller_identity.current.account_id]
      }]
    }
  }

  create_inline_policy = local.api_upload_enabled
  inline_policy_permissions = local.api_upload_enabled ? {
    AllowPutEventsToApiStatusBus = {
      effect    = "Allow"
      actions   = ["events:PutEvents"]
      resources = [local.api_status_event_bus_arn]
    }
  } : {}

  tags = local.tags
}
