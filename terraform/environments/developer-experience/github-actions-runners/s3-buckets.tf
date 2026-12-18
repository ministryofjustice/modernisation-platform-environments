data "aws_iam_policy_document" "s3_bucket" {
  count = local.is-development ? 1 : 0

  statement {
    sid    = "AllowBucketActions"
    effect = "Allow"
    actions = [
      "s3:ListBucket",
      "s3:GetBucketLocation",
      "s3:ListBucketVersions"
    ]
    resources = ["arn:aws:s3:::${local.bucket_name}"]
    principals {
      type        = "AWS"
      identifiers = [module.lambda_sync_iam_role[0].arn]
    }
  }

  statement {
    sid    = "AllowObjectActions"
    effect = "Allow"
    actions = [
      "s3:DeleteObject",
      "s3:GetObject",
      "s3:PutObject"
    ]
    resources = ["arn:aws:s3:::${local.bucket_name}/*"]
    principals {
      type        = "AWS"
      identifiers = [module.lambda_sync_iam_role[0].arn]
    }
  }
}

module "s3_bucket" {
  count = local.is-development ? 1 : 0

  source = "git::https://github.com/terraform-aws-modules/terraform-aws-s3-bucket.git?ref=65413ddedcd584e8e7601bc72792a827ec773c23" # v5.18.0

  bucket = local.bucket_name

  attach_policy                         = true
  policy                                = data.aws_iam_policy_document.s3_bucket[0].json
  attach_deny_insecure_transport_policy = true
  attach_require_latest_tls_policy      = true

  server_side_encryption_configuration = {
    rule = {
      bucket_key_enabled = true
      apply_server_side_encryption_by_default = {
        kms_master_key_id = module.kms_key[0].key_arn
        sse_algorithm     = "aws:kms"
      }
    }
  }

  versioning = {
    status = "Enabled"
  }
}
