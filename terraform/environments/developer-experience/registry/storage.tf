resource "aws_s3_bucket" "registry" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  bucket = "developer-experience-registry-${data.aws_caller_identity.current.account_id}"
}

resource "aws_s3_bucket_public_access_block" "registry" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  bucket                  = aws_s3_bucket.registry[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_versioning" "registry" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  bucket = aws_s3_bucket.registry[0].id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "registry" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  bucket = aws_s3_bucket.registry[0].id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

data "aws_iam_policy_document" "registry_bucket" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  statement {
    sid       = "DenyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [aws_s3_bucket.registry[0].arn, "${aws_s3_bucket.registry[0].arn}/*"]
    principals {
      type        = "*"
      identifiers = ["*"]
    }
    condition {
      test     = "Bool"
      variable = "aws:SecureTransport"
      values   = ["false"]
    }
  }
}

resource "aws_s3_bucket_policy" "registry" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  bucket = aws_s3_bucket.registry[0].id
  policy = data.aws_iam_policy_document.registry_bucket[0].json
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
    resources = [aws_s3_bucket.registry[0].arn]
  }
  statement {
    actions   = ["s3:GetObject", "s3:GetObjectVersion", "s3:PutObject", "s3:DeleteObject", "s3:ListMultipartUploadParts", "s3:AbortMultipartUpload"]
    resources = ["${aws_s3_bucket.registry[0].arn}/*"]
  }
}

resource "aws_iam_role_policy" "registry_storage" {
  count = local.registry_bootstrap_enabled ? 1 : 0

  name   = "registry-storage"
  role   = aws_iam_role.registry[0].id
  policy = data.aws_iam_policy_document.registry_storage[0].json
}
