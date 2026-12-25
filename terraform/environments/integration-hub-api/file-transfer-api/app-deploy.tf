data "aws_iam_policy_document" "app_deploy_assume_role" {
  statement {
    effect = "Allow"

    principals {
      type        = "Federated"
      identifiers = ["arn:aws:iam::${local.account_id}:oidc-provider/token.actions.githubusercontent.com"]
    }

    actions = ["sts:AssumeRoleWithWebIdentity"]

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "token.actions.githubusercontent.com:sub"
      values   = ["repo:ministryofjustice/integration-hub-file-transfer-api:environment:integration-hub-api-file-transfer-api-${local.environment}"]
    }
  }
}

data "aws_iam_policy_document" "app_deploy" {
  statement {
    effect = "Allow"
    actions = [
      "lambda:GetFunction",
      "lambda:GetFunctionConfiguration",
      "lambda:UpdateFunctionCode",
    ]
    resources = [
      module.lambda_api_authorizer.lambda_function_arn,
      module.lambda_api_docs.lambda_function_arn,
      module.lambda_status_projector.lambda_function_arn,
      module.lambda_transfer_status.lambda_function_arn,
      module.lambda_upload_ticket.lambda_function_arn,
    ]
  }
}

module "app_deploy" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/iam/aws//modules/iam-role"
  version = "6.12.0"

  name            = "${local.resource_name_prefix}-app-deploy"
  use_name_prefix = false
  tags            = local.tags

  source_trust_policy_documents = [data.aws_iam_policy_document.app_deploy_assume_role.json]

  create_inline_policy           = true
  source_inline_policy_documents = [data.aws_iam_policy_document.app_deploy.json]
}