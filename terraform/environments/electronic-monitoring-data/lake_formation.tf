# ------------------------------------------------------------------------
# Lake Formation - admin permissions
# https://user-guide.modernisation-platform.service.justice.gov.uk/runbooks/adding-admin-data-lake-formation-permissions.html
# ------------------------------------------------------------------------

locals {
  admin_roles = local.is-development ? "sandbox" : "data-eng"
}

data "aws_iam_role" "github_actions_role" {
  name = "github-actions-apply"
}

data "aws_iam_roles" "mod_plat_roles" {
  name_regex  = "AWSReservedSSO_modernisation-platform-${local.admin_roles}_.*"
  path_prefix = "/aws-reserved/sso.amazonaws.com/"
}

resource "aws_lakeformation_data_lake_settings" "settings" {
  admins = flatten(
    [
      "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/aws-reserved/sso.amazonaws.com/${data.aws_region.current.name}/${one(data.aws_iam_roles.mod_plat_roles.names)}",
      data.aws_iam_role.github_actions_role.arn,
      data.aws_iam_session_context.current.issuer_arn,
      [for share in local.analytical_platform_share : aws_iam_role.analytical_platform_share_role[share.target_account_name].arn],
      aws_iam_role.clean_after_dlt_load.arn,
      aws_iam_role.glue_db_count_metrics.arn,
      aws_iam_role.staging_db_janitor.arn,
      aws_iam_role.lake_formation_permission_granter.arn,
      "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/github-actions-plan",
      "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/github-actions-apply",
      "arn:aws:iam::${data.aws_caller_identity.current.account_id}:role/MemberInfrastructureAccess",
    ]
  )

  parameters = {
    "CROSS_ACCOUNT_VERSION" = "4"
  }
}

# ------------------------------------------------------------------------
# Lake Formation for glue_db_count_metrics
# The Lambda only needs to read catalog metadata to count databases.
# --------------------------------------------------------------------------

resource "aws_lakeformation_permissions" "glue_db_count_metrics_catalog_describe" {
  principal   = aws_iam_role.glue_db_count_metrics.arn
  permissions = ["DESCRIBE"]

  catalog_resource = true
}

resource "aws_lakeformation_lf_tag" "domain_tag" {
  key    = "domain"
  values = ["prisons", "probation", "electronic-monitoring"]
}

resource "aws_lakeformation_lf_tag" "sensitive_tag" {
  key    = "sensitive"
  values = ["true", "false"]
}

resource "aws_lakeformation_permissions" "domain_grant" {
  principal   = aws_iam_role.dataapi_cross_role.arn
  permissions = ["DESCRIBE", "ASSOCIATE", "GRANT_WITH_LF_TAG_EXPRESSION"]

  lf_tag {
    key    = aws_lakeformation_lf_tag.domain_tag.key
    values = aws_lakeformation_lf_tag.domain_tag.values
  }
}

resource "aws_lakeformation_permissions" "sensitive_grant" {
  principal   = aws_iam_role.dataapi_cross_role.arn
  permissions = ["DESCRIBE", "ASSOCIATE", "GRANT_WITH_LF_TAG_EXPRESSION"]

  lf_tag {
    key    = aws_lakeformation_lf_tag.sensitive_tag.key
    values = aws_lakeformation_lf_tag.sensitive_tag.values
  }
}

# ------------------------------------------------------------------------
# Lake Formation for FMS validation reporter
# The reporter only reads FMS audit and metadata tables.
# ------------------------------------------------------------------------

resource "aws_lakeformation_permissions" "fms_validation_reporter_database" {
  principal   = aws_iam_role.fms_validation_reporter.arn
  permissions = ["DESCRIBE"]

  database {
    name = "serco_fms${local.db_suffix}"
  }
}

resource "aws_lakeformation_permissions" "fms_validation_reporter_tables" {
  principal   = aws_iam_role.fms_validation_reporter.arn
  permissions = ["SELECT", "DESCRIBE"]

  table {
    database_name = "serco_fms${local.db_suffix}"
    wildcard      = true
  }
}

# ------------------------------------------------------------------------
# Lake Formation for downstream position reconciliation
# ------------------------------------------------------------------------

resource "aws_lakeformation_permissions" "merge_redrive_planner_database_access" {
  for_each = toset([
    "allied_mdss${local.db_suffix}",
    "staged_mdss${local.dbt_suffix}",
    "acquisitive_crime${local.dbt_suffix}",
    "data_insights${local.dbt_suffix}",
  ])

  principal   = aws_iam_role.merge_redrive_planner.arn
  permissions = ["DESCRIBE"]

  database {
    name = each.value
  }
}

resource "aws_lakeformation_permissions" "merge_redrive_planner_table_access" {
  for_each = {
    raw_position = {
      database = "allied_mdss${local.db_suffix}"
      table    = "position"
    }

    staged_position = {
      database = "staged_mdss${local.dbt_suffix}"
      table    = "position"
    }

    ac_position = {
      database = "acquisitive_crime${local.dbt_suffix}"
      table    = "position"
    }

    ac_device_activations = {
      database = "acquisitive_crime${local.dbt_suffix}"
      table    = "device_activations"
    }

    emdi_position = {
      database = "data_insights${local.dbt_suffix}"
      table    = "position"
    }

    emdi_device_activations = {
      database = "data_insights${local.dbt_suffix}"
      table    = "device_activations"
    }
  }

  principal   = aws_iam_role.merge_redrive_planner.arn
  permissions = ["SELECT", "DESCRIBE"]

  table {
    database_name = each.value.database
    name          = each.value.table
  }
}

# ------------------------------------------------------------------------
# Lake Formation for Observability Platform
# Limit Grafana Athena access to operational monitoring data only.
# ------------------------------------------------------------------------

resource "aws_lakeformation_permissions" "observability_platform_database" {
  principal   = data.aws_iam_role.observability_platform.arn
  permissions = ["DESCRIBE"]

  database {
    name = aws_glue_catalog_database.ops_monitoring.name
  }

  depends_on = [module.observability_platform_tenant]
}

resource "aws_lakeformation_permissions" "observability_platform_tables" {
  principal   = data.aws_iam_role.observability_platform.arn
  permissions = ["SELECT", "DESCRIBE"]

  table {
    database_name = aws_glue_catalog_database.ops_monitoring.name
    wildcard      = true
  }

  depends_on = [module.observability_platform_tenant]
}

# ------------------------------------------------------------------------
# Lake Formation - admin permissions
# https://user-guide.modernisation-platform.service.justice.gov.uk/runbooks/adding-admin-data-lake-formation-permissions.html
# ------------------------------------------------------------------------

module "lakeformation_registration_iam_role" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions

  source  = "terraform-aws-modules/iam/aws//modules/iam-role"
  version = "6.12.0"

  name            = "lakeformation-registration"
  use_name_prefix = "false"

  trust_policy_permissions = {
    TrustRoleAndServiceToAssume = {
      actions = [
        "sts:AssumeRole",
        "sts:SetContext"
      ]
      principals = [
        {
          type        = "Service"
          identifiers = ["lakeformation.amazonaws.com"]
        },
        {
          type        = "Service"
          identifiers = ["glue.amazonaws.com"]
        },
      ]
    }
  }

  create_inline_policy = true
  inline_policy_permissions = {
    S3BucketAccess = {
      effect    = "Allow"
      actions   = ["s3:ListBucket"]
      resources = [module.s3-create-a-derived-table-bucket.bucket.arn, module.s3-raw-formatted-data-bucket.bucket.arn]
    }
    S3ObjectAccess = {
      effect    = "Allow"
      actions   = ["s3:DeleteObject", "s3:GetObject", "s3:PutObject"]
      resources = ["${module.s3-create-a-derived-table-bucket.bucket.arn}/*", "${module.s3-raw-formatted-data-bucket.bucket.arn}/*"]
    }
    KMSKeyAccess = {
      effect = "Allow"
      actions = [
        "kms:Encrypt",
        "kms:Decrypt",
        "kms:ReEncrypt*",
        "kms:GenerateDataKey*",
        "kms:DescribeKey"
      ]
      resources = ["arn:aws:kms:eu-west-2:${local.env_account_id}:key/alias/aws/s3"]
    }
  }
}

