/**
  * This Terraform configuration defines an IAM role for CADeT (Create a Derived Table) with a trust policy that allows it to be assumed by a federated identity provider (Usually Airflow or GitHub Actions). The role is granted permissions to perform various actions on AWS Lake Formation and AWS Glue services.
  */
data "aws_region" "current" {}
data "aws_caller_identity" "current" {}

data "aws_iam_policy_document" "airflow_assume_role_policy" {
  statement {
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [var.identity_provider_arn]
    }
  }

  dynamic "statement" {
    for_each = length(var.extra_role_arns) > 0 ? [1] : []

    content {
      actions = ["sts:AssumeRole"]

      principals {
        type        = "AWS"
        identifiers = var.extra_role_arns
      }
    }
  }
}

resource "aws_iam_role" "cadet" {
  name               = "cadet"
  assume_role_policy = data.aws_iam_policy_document.airflow_assume_role_policy.json
}

data "aws_iam_policy_document" "cadet_policy" {
  #checkov:skip=CKV_AWS_356: LF requires "*". Resource level permissions handled by service
  #checkov:skip=CKV_AWS_111: LF requires "*". Resource level permissions handled by service
  statement {
    effect = "Allow"
    actions = [
      "lakeformation:*",
    ]
    resources = ["*"]
  }

  statement {
    effect = "Allow"
    actions = [
      "glue:GetTable",
      "glue:GetTables",
      "glue:GetDatabase",
      "glue:GetDatabases",
      "glue:CreateTable",
      "glue:DeleteTable",
      "glue:CreateDatabase",
      "glue:DeleteDatabase",
      "glue:UpdateTable",
      "glue:CreatePartition",
      "glue:GetPartition",
      "glue:UpdatePartition",
      "glue:BatchCreatePartition",
      "glue:BatchGetPartition",
      "glue:BatchDeletePartition",
      "glue:GetPartitions",
      "glue:GetDataCatalogEncryptionSettings",
    ]
    resources = ["*"]
  }

  statement {
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:GetQueryResultsStream",
      "athena:StopQueryExecution",
      "athena:GetWorkGroup",
      "athena:GetDataCatalog",
    ]
    resources = [
      var.athena_workgroup_arn,
      "arn:aws:athena:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:datacatalog/*"
    ]
  }

  # S3 Staging / Target Bucket (Where dbt writes table data & Iceberg/Parquet files)
  # Note: Even with Lake Formation, dbt-athena uses boto3 directly to clean up S3 prefixes on table drops/rebuilds
  statement {
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
      "s3:GetBucketLocation",
      "s3:AbortMultipartUpload",
      "s3:ListMultipartUploadParts",
    ]
    resources = flatten([
      for bucket in var.dbt_target_buckets : [
        "arn:aws:s3:::${bucket}",
        "arn:aws:s3:::${bucket}/*"
      ]
    ])
  }

  # S3 Athena Query Results / Staging Bucket (Configured as s3_staging_dir in dbt profiles.yml)
  statement {
    effect = "Allow"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
      "s3:GetBucketLocation",
      "s3:AbortMultipartUpload",
      "s3:ListMultipartUploadParts",
    ]
    resources = [
      "arn:aws:s3:::${var.athena_results_bucket}",
      "arn:aws:s3:::${var.athena_results_bucket}/*"
    ]
  }

  statement {
    effect = "Allow"

    actions = [
      "kms:Decrypt",
      "kms:DescribeKey",
      "kms:Encrypt",
      "kms:GenerateDataKey*",
      "kms:ReEncrypt*"
    ]

    resources = [
      var.kms_key_arn
    ]
  }
}

resource "aws_iam_role_policy" "cadet_policy" {
  name   = "cadet"
  role   = aws_iam_role.cadet.id
  policy = data.aws_iam_policy_document.cadet_policy.json
}
