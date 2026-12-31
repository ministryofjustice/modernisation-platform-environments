
data "aws_iam_policy_document" "file_transfer_tls" {
  for_each = local.s3_bucket_configuration

  statement {
    sid       = "denyInsecureTransport"
    effect    = "Deny"
    actions   = ["s3:*"]
    resources = [module.s3_bucket[each.key].s3_bucket_arn, "${module.s3_bucket[each.key].s3_bucket_arn}/*"]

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

data "aws_iam_policy_document" "file_transfer" {
  for_each = local.s3_bucket_configuration

  source_policy_documents = concat(
    [data.aws_iam_policy_document.file_transfer_tls[each.key].json],
    each.key == "incoming" && local.api_upload_enabled ? [data.aws_iam_policy_document.api_incoming_upload[0].json] : [],
  )

  dynamic "statement" {
    for_each = each.key == "incoming" ? [] : [each.key]

    content {
      sid       = "DenyUnauthorisedObjectAccess"
      effect    = "Deny"
      actions   = ["s3:*"]
      resources = ["${module.s3_bucket[each.key].s3_bucket_arn}/*"]

      principals {
        type        = "*"
        identifiers = ["*"]
      }

      condition {
        test     = "ArnNotLike"
        variable = "aws:PrincipalArn"
        values   = local.s3_object_access_principals[statement.value]
      }
    }
  }

  dynamic "statement" {
    for_each = contains(["quarantine", "investigation"], each.key) ? [each.key] : []

    content {
      sid       = "AllowSsoBucketListing"
      effect    = "Allow"
      actions   = ["s3:GetBucketLocation", "s3:ListBucket", "s3:ListBucketVersions"]
      resources = [module.s3_bucket[each.key].s3_bucket_arn]

      principals {
        type        = "AWS"
        identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
      }

      condition {
        test     = "ArnLike"
        variable = "aws:PrincipalArn"
        values = [
          # Identity Center roles omit the region when hosted in us-east-1, but
          # include it for other home regions. Both patterns are needed: an empty
          # wildcard in the second pattern would leave two slashes in the ARN.
          # Remove the first pattern if us-east-1 roles are not needed in any environment.
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/aws-reserved/sso.amazonaws.com/AWSReservedSSO_*",
          "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/aws-reserved/sso.amazonaws.com/*/AWSReservedSSO_*",
        ]
      }
    }
  }
}

data "aws_iam_policy_document" "s3_audit" {
  statement {
    sid     = "AWSCloudTrailAclCheck"
    effect  = "Allow"
    actions = ["s3:GetBucketAcl"]
    resources = [
      "arn:aws:s3:::${local.application_name}-${local.environment}-cloudtrail-logs"
    ]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = ["arn:aws:cloudtrail:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:trail/${local.application_name}-${local.environment}-s3-data-events"]
    }
  }

  statement {
    sid     = "AWSCloudTrailWrite"
    effect  = "Allow"
    actions = ["s3:PutObject"]
    resources = [
      "arn:aws:s3:::${local.application_name}-${local.environment}-cloudtrail-logs/s3-data-events/AWSLogs/${data.aws_caller_identity.current.account_id}/*"
    ]

    principals {
      type        = "Service"
      identifiers = ["cloudtrail.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "aws:SourceArn"
      values   = ["arn:aws:cloudtrail:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:trail/${local.application_name}-${local.environment}-s3-data-events"]
    }

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }
  }
}