module "registry_bucket" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  source = "git::https://github.com/terraform-aws-modules/terraform-aws-s3-bucket.git?ref=dd0c434de5e74d8864e249ee020d917b076b6e32" # v5.15.4

  bucket        = "developer-experience-registry-${data.aws_caller_identity.current.account_id}"
  force_destroy = false

  block_public_acls        = true
  block_public_policy      = true
  ignore_public_acls       = true
  restrict_public_buckets  = true
  control_object_ownership = true
  object_ownership         = "BucketOwnerEnforced"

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

data "aws_iam_policy_document" "registry_assume_role" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]
    principals {
      type        = "Federated"
      identifiers = [data.aws_iam_openid_connect_provider.cloud_platform[0].arn]
    }
    condition {
      test     = "StringEquals"
      variable = "${trimprefix(data.aws_iam_openid_connect_provider.cloud_platform[0].url, "https://")}:sub"
      values   = ["system:serviceaccount:${local.registry_namespace}:${local.registry_sa}"]
    }
    condition {
      test     = "StringEquals"
      variable = "${trimprefix(data.aws_iam_openid_connect_provider.cloud_platform[0].url, "https://")}:aud"
      values   = ["sts.amazonaws.com"]
    }
  }
}

resource "aws_iam_role" "registry" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  name               = "registry-artifactory"
  assume_role_policy = data.aws_iam_policy_document.registry_assume_role[0].json
}

data "aws_iam_policy_document" "registry_storage" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  statement {
    actions   = ["s3:GetBucketLocation", "s3:ListBucket", "s3:ListBucketVersions", "s3:ListBucketMultipartUploads"]
    resources = [module.registry_bucket[0].s3_bucket_arn]
  }
  statement {
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:DeleteObject", "s3:ListMultipartUploadParts", "s3:AbortMultipartUpload"]
    resources = ["${module.registry_bucket[0].s3_bucket_arn}/*"]
  }
  statement {
    actions   = ["kms:Decrypt", "kms:GenerateDataKey"]
    resources = [module.kms_key[0].key_arn]
  }
}

resource "aws_iam_role_policy" "registry_storage" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  name   = "registry-storage"
  role   = aws_iam_role.registry[0].id
  policy = data.aws_iam_policy_document.registry_storage[0].json
}
