# Role the "Upload to S3" workflow of ministryofjustice/laa-monthly-payment-load assumes, to copy the payment load
# Lambda's function and layer zips to the shared bucket. The GitHub OIDC provider is created by MP bootstrapping.
# The sub has no wildcard: each account trusts only the GitHub environment of the same name, and that environment's
# deployment branch rule decides which branches can reach it.
module "github_actions_payment_load_oidc_role" {
  source              = "github.com/ministryofjustice/modernisation-platform-github-oidc-role?ref=b40748ec162b446f8f8d282f767a85b6501fd192" # v4.0.0
  github_repositories = ["ministryofjustice/laa-monthly-payment-load"]
  role_name           = "github-actions-laa-monthly-payment-load"
  subject_claim       = "environment:${local.environment}"
  policy_arns         = [] # the module attaches ReadOnlyAccess by default
  policy_jsons        = [data.aws_iam_policy_document.github_actions_payment_load_oidc_policy.json]
  tags = merge(local.tags,
    { Name = "github-actions-laa-monthly-payment-load" }
  )
}

# The shared bucket has no customer-managed KMS key (SSE-S3), so no KMS permissions
data "aws_iam_policy_document" "github_actions_payment_load_oidc_policy" {
  statement {
    sid       = "ReadWritePaymentLoadArtifacts"
    effect    = "Allow"
    actions   = ["s3:GetObject", "s3:PutObject"]
    resources = ["${aws_s3_bucket.ccms_ebs_shared.arn}/lambda_delivery/payment_load/*"]
  }

  # Without it, HeadObject on a zip not yet uploaded returns 403 instead of 404, and the upload stops
  statement {
    sid       = "ListPaymentLoadArtifacts"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [aws_s3_bucket.ccms_ebs_shared.arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["lambda_delivery/payment_load/*"]
    }
  }
}
