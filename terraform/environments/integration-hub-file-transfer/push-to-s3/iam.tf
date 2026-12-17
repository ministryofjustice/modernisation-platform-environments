data "aws_s3_bucket" "clean" {
  bucket = local.clean_bucket_name
}

data "aws_kms_key" "clean" {
  key_id = local.clean_kms_key_alias
}

data "aws_iam_policy_document" "delivery" {
  for_each = local.push_to_s3_entries

  statement {
    sid       = "ReadConfiguredSourceVersion"
    effect    = "Allow"
    actions   = ["s3:GetObjectVersion"]
    resources = ["${data.aws_s3_bucket.clean.arn}/${each.value.identity}${each.value.source_prefix}*"]
  }

  statement {
    sid       = "DecryptConfiguredSource"
    effect    = "Allow"
    actions   = ["kms:Decrypt"]
    resources = [data.aws_kms_key.clean.arn]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["s3.eu-west-2.amazonaws.com"]
    }

    condition {
      test     = "ArnLike"
      variable = "kms:EncryptionContext:aws:s3:arn"
      values = [
        data.aws_s3_bucket.clean.arn,
        "${data.aws_s3_bucket.clean.arn}/${each.value.identity}${each.value.source_prefix}*",
      ]
    }
  }

  statement {
    sid    = "WriteConfiguredDestination"
    effect = "Allow"
    actions = [
      "s3:AbortMultipartUpload",
      "s3:ListMultipartUploadParts",
      "s3:PutObject",
    ]
    resources = [
      "arn:aws:s3:::${each.value.action.push_to_s3.bucket_id}/${each.value.action.push_to_s3.destination_prefix}*",
    ]

    # Restrict writes to the expected bucket owner account so deliveries can
    # target buckets outside the AWS organisation without allowing delivery if
    # a bucket is recreated in or moved to another account.
    condition {
      test     = "StringEquals"
      variable = "aws:ResourceAccount"
      values   = [each.value.action.push_to_s3.destination_account_id]
    }
  }

  statement {
    sid    = "EncryptConfiguredDestination"
    effect = "Allow"
    actions = [
      "kms:Decrypt",
      "kms:Encrypt",
      "kms:GenerateDataKey*",
    ]
    resources = [each.value.action.push_to_s3.kms_key_arn]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["s3.eu-west-2.amazonaws.com"]
    }

    condition {
      test     = "ArnLike"
      variable = "kms:EncryptionContext:aws:s3:arn"
      values = [
        "arn:aws:s3:::${each.value.action.push_to_s3.bucket_id}",
        "arn:aws:s3:::${each.value.action.push_to_s3.bucket_id}/${each.value.action.push_to_s3.destination_prefix}*",
      ]
    }
  }
}

module "iam_policy_delivery" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/iam/aws//modules/iam-policy"
  version = "6.11.3"

  for_each = local.push_to_s3_entries

  name        = local.delivery_resource_names[each.key]
  description = "Deliver one configured Integration Hub prefix to its S3 destination"
  policy      = data.aws_iam_policy_document.delivery[each.key].json

  tags = local.tags
}

module "iam_role_delivery" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  source  = "terraform-aws-modules/iam/aws//modules/iam-role"
  version = "6.11.3"

  for_each = local.push_to_s3_entries

  create          = true
  use_name_prefix = false
  name            = local.delivery_resource_names[each.key]

  trust_policy_permissions = {
    AllowPushToS3Lambda = {
      effect  = "Allow"
      actions = ["sts:AssumeRole"]
      principals = [{
        type        = "AWS"
        identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
      }]
      condition = [{
        test     = "ArnEquals"
        variable = "aws:PrincipalArn"
        values   = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/${local.lambda_role_name}"]
      }]
    }
  }

  policies = {
    delivery = module.iam_policy_delivery[each.key].arn
  }

  tags = local.tags
}