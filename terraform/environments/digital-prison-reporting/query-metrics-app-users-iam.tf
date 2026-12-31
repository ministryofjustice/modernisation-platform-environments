
locals {
  query_metrics_irsa_role_names = {
    "development"   = "cloud-platform-irsa-3739a425bca4aefd-live"
    "test"          = "cloud-platform-irsa-eb059954cafd26dc-live"
    "preproduction" = "cloud-platform-irsa-0ad335feff2e4409-live"
    "production"    = "cloud-platform-irsa-45f6dc469ea139f9-live"
  }
}

data "aws_iam_policy_document" "query_metrics_permissions" {
  statement {
    sid = "RunQueriesInWorkgroups"
    actions = [
      "athena:StartQueryExecution",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:StopQueryExecution",
      "athena:GetWorkGroup"
    ]
    resources = [
      module.athena_workgroup_analytics_generic.arn,
      module.athena_workgroup_reporting_app["prisons"].arn,
      module.athena_workgroup_reporting_app["probation"].arn
    ]
  }

  # Looking up any catalog is harmless. A query only reads data through a federated catalog if the role can invoke
  # its connector, and through AwsDataCatalog if the role can read the Glue tables.
  statement {
    sid       = "GetDataCatalogs"
    actions   = ["athena:GetDataCatalog"]
    resources = ["arn:aws:athena:${local.account_region}:${local.account_id}:datacatalog/*"]
  }

  statement {
    sid = "ReadOwnRedshiftSecret"
    actions = [
      "secretsmanager:GetSecretValue",
      "secretsmanager:DescribeSecret"
    ]
    resources = [aws_secretsmanager_secret.redshift_app_user["query_metrics"].arn]
  }

  statement {
    sid       = "DecryptOwnRedshiftSecret"
    actions   = ["kms:Decrypt"]
    resources = [aws_kms_key.redshift-kms-key.arn]

    condition {
      test     = "StringEquals"
      variable = "kms:ViaService"
      values   = ["secretsmanager.${local.account_region}.amazonaws.com"]
    }
  }
}

resource "aws_iam_policy" "query_metrics_permissions" {
  name        = "${local.project}-datahub-query-metrics"
  description = "The query metrics app needed permissions"
  policy      = data.aws_iam_policy_document.query_metrics_permissions.json
}


data "aws_iam_policy_document" "query_metrics_assume" {
  statement {
    actions = [
      "sts:AssumeRole",
      "sts:TagSession"
    ]

    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${local.cloud_platform_account_id}:root"]
    }

    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values = [
        "arn:aws:iam::${local.cloud_platform_account_id}:role/${local.query_metrics_irsa_role_names[local.environment]}"
      ]
    }
  }
}

resource "aws_iam_role" "query_metrics" {
  name                  = "${local.project}-datahub-query-metrics"
  description           = "The query metrics app's role, assumed from its IRSA role in Cloud Platform"
  assume_role_policy    = data.aws_iam_policy_document.query_metrics_assume.json
  force_detach_policies = true

  tags = merge(
    local.all_tags,
    {
      dpr-name           = "${local.project}-datahub-query-metrics"
      dpr-resource-type  = "iam"
      dpr-jira           = "PDHD-386"
      dpr-resource-group = "Front-End"
    }
  )
}
