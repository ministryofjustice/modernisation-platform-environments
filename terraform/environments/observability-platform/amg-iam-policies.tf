data "aws_iam_policy_document" "amazon_managed_grafana_remote_cloudwatch" {
  statement {
    sid     = "AllowAssumeRole"
    effect  = "Allow"
    actions = ["sts:AssumeRole"]
    resources = [
      for account in local.amg_aws_accounts : format(
        "arn:aws:iam::%s:role/observability-platform",
        account == "modernisation-platform" ? local.environment_management.modernisation_platform_account_id : local.environment_management.account_ids[account]
      )
    ]
  }
}

module "amazon_managed_grafana_remote_cloudwatch_iam_policy" {
  #checkov:skip=CKV_TF_1:Module is from Terraform registry
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions

  source  = "terraform-aws-modules/iam/aws//modules/iam-policy"
  version = "6.12.0"

  name_prefix = "amazon-managed-grafana-remote-cloudwatch"
  description = "IAM Policy"

  policy = data.aws_iam_policy_document.amazon_managed_grafana_remote_cloudwatch.json
}
