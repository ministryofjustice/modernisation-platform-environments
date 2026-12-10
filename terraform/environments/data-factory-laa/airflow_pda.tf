locals {
  # Both workspaces trust the test Airflow cluster through their own OIDC provider.
  airflow_pda_enabled = contains(["test", "preproduction"], local.environment)

  # condition-key prefix derived from the provider arn, e.g. oidc.eks.eu-west-2.amazonaws.com/id/<id>
  airflow_pda_oidc_issuer = element(split("oidc-provider/", module.airflow_oidc.oidc_arn), 1)

  airflow_pda_glue_arn_prefix   = "arn:aws:glue:${local.current_account_region}:${local.current_account_id}"
  airflow_pda_athena_arn_prefix = "arn:aws:athena:${local.current_account_region}:${local.current_account_id}"

  # shared laa workgroup for the source read only, laa-pda for the rest
  airflow_pda_source_workgroup = "laa"
  airflow_pda_load_workgroup   = "laa-pda"

  # s3 exception for the source read, pending sign-off
  airflow_pda_laa_results_access     = true
  airflow_pda_laa_results_bucket_arn = module.data_lake_buckets["aws-athena-query-results"].bucket.arn
  airflow_pda_laa_results_prefix     = "athena-results/airflow_pda"

  airflow_pda_source_database = "data-claims"
  airflow_pda_source_table    = "submission"
  airflow_pda_target_database = "pda-raw"

  airflow_pda_dms_source_prefix = "data_claims/claims/submission"
}

# trust: only the pda workflow's service account on the airflow compute cluster

data "aws_iam_policy_document" "airflow_pda_trust" {
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = [module.airflow_oidc.oidc_arn]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.airflow_pda_oidc_issuer}:aud"
      values   = ["sts.amazonaws.com"]
    }

    condition {
      test     = "StringEquals"
      variable = "${local.airflow_pda_oidc_issuer}:sub"
      values   = ["system:serviceaccount:mwaa:laa-df-pda${local.environment == "preproduction" ? "-pprod" : ""}"]
    }
  }
}

resource "aws_iam_role" "airflow_pda" {
  count = local.airflow_pda_enabled ? 1 : 0

  name               = "airflow_pda"
  assume_role_policy = data.aws_iam_policy_document.airflow_pda_trust.json

  tags = local.tags
}

# managed query results, so no s3 access needed
resource "aws_athena_workgroup" "airflow_pda" {
  count = local.airflow_pda_enabled ? 1 : 0

  name = local.airflow_pda_load_workgroup

  configuration {
    #checkov:skip=CKV_AWS_159: managed query results are encrypted by athena
    enforce_workgroup_configuration    = true
    publish_cloudwatch_metrics_enabled = true

    engine_version {
      selected_engine_version = "Athena engine version 3"
    }

    managed_query_results_configuration {
      enabled = true
    }
  }

  tags = local.tags
}

# laa writes results to s3; scope the role to its own prefix
data "aws_iam_policy_document" "airflow_pda_laa_results" {
  statement {
    sid       = "LaaResultsBucketLocation"
    actions   = ["s3:GetBucketLocation"]
    resources = [local.airflow_pda_laa_results_bucket_arn]
  }

  statement {
    sid       = "LaaResultsList"
    actions   = ["s3:ListBucket"]
    resources = [local.airflow_pda_laa_results_bucket_arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values   = ["${local.airflow_pda_laa_results_prefix}/*"]
    }
  }

  statement {
    sid = "LaaResultsObjects"
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:AbortMultipartUpload",
      "s3:ListMultipartUploadParts",
    ]
    resources = ["${local.airflow_pda_laa_results_bucket_arn}/${local.airflow_pda_laa_results_prefix}/*"]
  }
}

data "aws_iam_policy_document" "airflow_pda_permissions" {
  source_policy_documents = local.airflow_pda_laa_results_access ? [data.aws_iam_policy_document.airflow_pda_laa_results.json] : []

  statement {
    sid       = "DmsSourceList"
    effect    = "Allow"
    actions   = ["s3:ListBucket"]
    resources = [module.data_lake_buckets["raw"].bucket.arn]

    condition {
      test     = "StringLike"
      variable = "s3:prefix"
      values = [
        local.airflow_pda_dms_source_prefix,
        "${local.airflow_pda_dms_source_prefix}/",
        "${local.airflow_pda_dms_source_prefix}/*",
      ]
    }
  }

  statement {
    sid     = "DmsSourceRead"
    effect  = "Allow"
    actions = ["s3:GetBucketLocation", "s3:GetObject"]
    resources = [
      module.data_lake_buckets["raw"].bucket.arn,
      "${module.data_lake_buckets["raw"].bucket.arn}/${local.airflow_pda_dms_source_prefix}/*",
    ]
  }

  statement {
    sid    = "AthenaQueryExecution"
    effect = "Allow"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:GetQueryResultsStream",
      "athena:StopQueryExecution",
      "athena:GetWorkGroup",
    ]
    resources = [
      "${local.airflow_pda_athena_arn_prefix}:workgroup/${local.airflow_pda_source_workgroup}",
      "${local.airflow_pda_athena_arn_prefix}:workgroup/${local.airflow_pda_load_workgroup}",
    ]
  }

  statement {
    sid    = "GlueReadMetadata"
    effect = "Allow"
    actions = [
      "glue:GetDatabase",
      "glue:GetTable",
      "glue:GetPartitions",
    ]
    resources = [
      "${local.airflow_pda_glue_arn_prefix}:catalog",
      "${local.airflow_pda_glue_arn_prefix}:database/${local.airflow_pda_source_database}",
      "${local.airflow_pda_glue_arn_prefix}:database/${local.airflow_pda_target_database}",
      "${local.airflow_pda_glue_arn_prefix}:table/${local.airflow_pda_source_database}/${local.airflow_pda_source_table}",
      "${local.airflow_pda_glue_arn_prefix}:table/${local.airflow_pda_target_database}/*",
    ]
  }

  statement {
    sid     = "GlueCommitIcebergDestination"
    effect  = "Allow"
    actions = ["glue:UpdateTable"]
    resources = [
      "${local.airflow_pda_glue_arn_prefix}:catalog",
      "${local.airflow_pda_glue_arn_prefix}:database/${local.airflow_pda_target_database}",
      "${local.airflow_pda_glue_arn_prefix}:table/${local.airflow_pda_target_database}/*",
    ]
  }

  statement {
    #checkov:skip=CKV_AWS_356: lakeformation:GetDataAccess does not support resource-level permissions
    #checkov:skip=CKV_AWS_111: lakeformation:GetDataAccess does not support resource-level permissions
    sid       = "LakeFormationDataAccess"
    effect    = "Allow"
    actions   = ["lakeformation:GetDataAccess"]
    resources = ["*"]
  }

  # data lake key: glue catalog encryption, and sse-kms on laa's query results
  statement {
    sid       = "DataLakeKmsKey"
    effect    = "Allow"
    actions   = ["kms:Decrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
    resources = [aws_kms_key.data_lake_kms_key.arn]
  }
}

resource "aws_iam_role_policy" "airflow_pda_permissions" {
  count = local.airflow_pda_enabled ? 1 : 0

  name   = "airflow-pda-permissions"
  role   = aws_iam_role.airflow_pda[0].id
  policy = data.aws_iam_policy_document.airflow_pda_permissions.json
}

# lake formation: source, read office codes from data_claims.submission
resource "aws_lakeformation_permissions" "airflow_pda_source_database" {
  count = local.airflow_pda_enabled ? 1 : 0

  principal   = aws_iam_role.airflow_pda[0].arn
  permissions = ["DESCRIBE"]

  database {
    name = local.airflow_pda_source_database
  }
}

resource "aws_lakeformation_permissions" "airflow_pda_default_database" {
  # Only test has a default Glue database.
  count = local.is-test ? 1 : 0

  principal   = aws_iam_role.airflow_pda[0].arn
  permissions = ["DESCRIBE"]

  database {
    name = "default"
  }
}

resource "aws_lakeformation_permissions" "airflow_pda_source_table" {
  count = local.airflow_pda_enabled ? 1 : 0

  principal   = aws_iam_role.airflow_pda[0].arn
  permissions = ["SELECT", "DESCRIBE"]

  table {
    database_name = local.airflow_pda_source_database
    name          = local.airflow_pda_source_table
  }
}

# lake formation: destination, see pda-raw and insert into its tables

resource "aws_lakeformation_permissions" "airflow_pda_destination_database" {
  count = local.airflow_pda_enabled ? 1 : 0

  principal   = aws_iam_role.airflow_pda[0].arn
  permissions = ["DESCRIBE"]

  database {
    name = local.airflow_pda_target_database
  }

  depends_on = [module.databases]
}

# wildcard covers all current and future tables in pda_raw
resource "aws_lakeformation_permissions" "airflow_pda_destination_tables" {
  count = local.airflow_pda_enabled ? 1 : 0

  principal   = aws_iam_role.airflow_pda[0].arn
  permissions = ["SELECT", "INSERT", "DESCRIBE", "ALTER"]

  table {
    database_name = local.airflow_pda_target_database
    wildcard      = true
  }

  depends_on = [module.databases]
}

output "airflow_pda_load_workgroup" {
  value = local.airflow_pda_enabled ? aws_athena_workgroup.airflow_pda[0].name : null
}

output "airflow_pda_source_output_location" {
  description = "pass to the extractor as the source query output location"
  value       = "s3://${module.data_lake_buckets["aws-athena-query-results"].bucket.id}/${local.airflow_pda_laa_results_prefix}/"
}
