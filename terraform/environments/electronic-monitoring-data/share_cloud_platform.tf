locals {
  env_ = "${local.environment_shorthand}_"
  iam-dev = local.environment_shorthand == "dev" ? [
    var.cloud-platform-iam-dev,
  ] : null

  iam-test = local.environment_shorthand == "test" ? [
    var.cloud-platform-iam-dev,
    var.cloud-platform-iam-preprod,
    var.cloud-platform-iam-prod,
  ] : null

  iam-preprod = local.environment_shorthand == "preprod" ? [
    var.cloud-platform-iam-preprod
  ] : null

  iam-prod = local.environment_shorthand == "prod" ? [
    var.cloud-platform-iam-prod
  ] : null

  am_tables_to_share = [
    "am_contact_history",
    "am_equipment_details",
    "am_incident",
    "am_order_details",
    "am_services",
    "am_violations",
    "am_visit_details",
  ]

  tables_to_share = [
    "contact_history",
    "equipment_details",
    "event_history",
    "incident",
    "order_details",
    "services",
    "suspension_of_visits",
    "violations",
    "visit_details"
  ]

  emd_api_role = local.is-development ? ["arn:aws:iam::${local.account_ids["cloud-platform"]}:role/cloud-platform-irsa-746edf975eef164d-live"] : []

  table_filters = merge(
    {
      for table in local.tables_to_share : table => "specials_flag=0"
    },
    local.am_table_filters
  )

  specials_table_filters = merge(
    {
      for table in local.tables_to_share : table => ""
    },
    local.am_table_filters
  )

  am_table_filters = {
    for table in local.am_tables_to_share : table => ""
  }

  resolved-cloud-platform-iam-roles = coalesce(local.iam-dev, local.iam-test, local.iam-preprod, local.iam-prod)

  # Setting glue ARNs to limit access to production API mart
  cmt_glue_arns = local.is-production ? [
    "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:catalog",
    "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/staged_fms_${local.env_}dbt",
    "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/staged_fms_${local.env_}dbt/*"
    ] : [
    "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:catalog",
    "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/historic_api_mart",
    "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/historic_api_mart/*",
    "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/staged_fms_${local.env_}dbt",
    "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/staged_fms_${local.env_}dbt/*"
  ]
  ac_cloud_platform_iam_roles = local.is-development || local.is-test ? [
    "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/${var.cloud-platform-crime-matching-api-iam-dev}",
    "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/${var.cloud-platform-crime-matching-algorithm-iam-dev}",
    ] : local.is-preproduction ? [
    "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/${var.cloud-platform-crime-matching-api-iam-preprod}",
    "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/${var.cloud-platform-crime-matching-algorithm-iam-preprod}",
    ] : [
    "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/${var.cloud-platform-crime-matching-api-iam-prod}",
    "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/${var.cloud-platform-crime-matching-algorithm-iam-prod}",
  ]
  iam_role_validation_db = local.is-test ? [
    "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/cloud-platform-irsa-7255c33b35507f31-live",
    "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/cloud-platform-irsa-21220dacf93f9ac4-live",
    ] : local.is-production ? [
    "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/cloud-platform-irsa-a7f6cc937a0f63ce-live",
  ] : []
  iam_role_data_api = local.is-test ? [
    "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/cloud-platform-irsa-21220dacf93f9ac4-live",
  ] : []
  iam_role_ear_sar_db = local.is-preproduction ? "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/cloud-platform-irsa-7255c33b35507f31-live" : local.is-production ? "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/cloud-platform-irsa-a7f6cc937a0f63ce-live" : ""
  emdi_cp_roles = local.is-development || local.is-test ? [
    var.cloud-platform-emdi-iam-dev
    ] : local.is-preproduction ? [var.cloud-platform-emdi-iam-preprod] : [
    var.cloud-platform-emdi-iam-prod
  ]
  test_tags_irsa = local.is-development ? "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/cloud-platform-irsa-7255c33b35507f31-live" : local.is-test ? "arn:aws:iam::${local.account_ids["cloud-platform"]}:role/cloud-platform-irsa-a7f6cc937a0f63ce-live" : ""
}

variable "cloud-platform-iam-dev" {
  type        = string
  description = "IAM role that our API in Cloud Platform will use to connect to this role."
  default     = "arn:aws:iam::754256621582:role/cloud-platform-irsa-6ab6c596b45e90b3-live"
}

variable "cloud-platform-iam-preprod" {
  type        = string
  description = "IAM role that our API in Cloud Platform will use to connect to this role."
  default     = "arn:aws:iam::754256621582:role/cloud-platform-irsa-bca231f5681d29c6-live"
}

variable "cloud-platform-iam-prod" {
  type        = string
  description = "IAM role that our API in Cloud Platform will use to connect to this role."
  default     = "arn:aws:iam::754256621582:role/cloud-platform-irsa-7a81f92a48491ef0-live"
}

variable "cloud-platform-crime-matching-api-iam-dev" {
  type        = string
  description = "IAM role that the crime matching API in Cloud Platform will use to connect to this role."
  default     = "cloud-platform-irsa-6e3937460af175fd-live"
}

variable "cloud-platform-crime-matching-algorithm-iam-dev" {
  type        = string
  description = "IAM role that the crime matching algorithm in Cloud Platform will use to connect to this role."
  default     = "cloud-platform-irsa-65e2e0ef1e64c470-live"
}

variable "cloud-platform-crime-matching-api-iam-preprod" {
  type        = string
  description = "IAM role that the crime matching API in Cloud Platform will use to connect to this role."
  default     = "cloud-platform-irsa-42e2b12480318007-live"
}

variable "cloud-platform-crime-matching-algorithm-iam-preprod" {
  type        = string
  description = "IAM role that the crime matching algorithm in Cloud Platform will use to connect to this role."
  default     = "cloud-platform-irsa-6ca3fa16de5344f0-live"
}

variable "cloud-platform-crime-matching-api-iam-prod" {
  type        = string
  description = "IAM role that the crime matching API in Cloud Platform will use to connect to this role."
  default     = "cloud-platform-irsa-ac8e98221b4a2318-live"
}

variable "cloud-platform-crime-matching-algorithm-iam-prod" {
  type        = string
  description = "IAM role that the crime matching algorithm in Cloud Platform will use to connect to this role."
  default     = "cloud-platform-irsa-17b37c1d3aaf1334-live"
}

variable "cloud-platform-emdi-iam-dev" {
  type        = string
  description = "IAM role that the EDMI API in Cloud Platform will use to connect to this role."
  default     = "arn:aws:iam::754256621582:role/cloud-platform-irsa-18caab25332f152c-live"
}

variable "cloud-platform-emdi-iam-preprod" {
  type        = string
  description = "IAM role that the EDMI pp API in Cloud Platform will use to connect to this role."
  default     = "arn:aws:iam::754256621582:role/cloud-platform-irsa-52863d2d74321cf9-live"
}

variable "cloud-platform-emdi-iam-prod" {
  type        = string
  description = "IAM role that the EDMI prod API in Cloud Platform will use to connect to this role."
  default     = "arn:aws:iam::754256621582:role/cloud-platform-irsa-0cdef4dda9bc23b1-live"
}

resource "aws_lakeformation_resource" "data_bucket" {
  arn      = module.s3-create-a-derived-table-bucket.bucket.arn
  role_arn = module.lakeformation_registration_iam_role.arn
}

resource "aws_lakeformation_resource" "raw_formatted_data_bucket" {
  arn      = module.s3-raw-formatted-data-bucket.bucket.arn
  role_arn = module.lakeformation_registration_iam_role.arn
}

module "emd_ears_sars_cp_role" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions
  count   = local.is-preproduction || local.is-production ? 1 : 0
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role"
  version = "6.12.0"

  trusted_role_arns = flatten([
    data.aws_iam_roles.mod_plat_roles.arns,
    local.iam_role_ear_sar_db,
  ])

  create_role       = true
  role_requires_mfa = false

  role_name = "emd_ear_sars_${local.environment_shorthand}"

  tags = local.tags
}

module "emd_validation_db_role" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions
  count   = local.is-test || local.is-production ? 1 : 0
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role"
  version = "6.12.0"

  trusted_role_arns = flatten([
    data.aws_iam_roles.mod_plat_roles.arns,
    local.iam_role_validation_db,
  ])

  create_role       = true
  role_requires_mfa = false

  role_name = "emd_validation_db_read_data_${local.environment_shorthand}"

  tags = local.tags
}

module "emd_data_api_role" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions
  count   = local.is-test ? 1 : 0
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role"
  version = "6.12.0"

  trusted_role_arns = flatten([
    data.aws_iam_roles.mod_plat_roles.arns,
    local.iam_role_data_api,
  ])

  create_role       = true
  role_requires_mfa = false

  role_name = "emd_data_api_read_data_${local.environment_shorthand}"

  tags = local.tags
}

module "emd_update_p1_cp_role" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions
  count   = local.is-preproduction || local.is-production ? 1 : 0
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role"
  version = "6.12.0"

  trusted_role_arns = flatten([
    data.aws_iam_roles.mod_plat_roles.arns,
    local.iam_role_ear_sar_db,
  ])

  create_role       = true
  role_requires_mfa = false

  role_name = "emd_update_p1_${local.environment_shorthand}"

  tags = local.tags
}

module "emd_test_tags_role" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions
  count   = local.is-development || local.is-test ? 1 : 0
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role"
  version = "6.12.0"

  trusted_role_arns = flatten([
    data.aws_iam_roles.mod_plat_roles.arns,
    local.test_tags_irsa,
  ])

  create_role       = true
  role_requires_mfa = false

  role_name = "emd_test_tags_${local.environment_shorthand}"

  tags = local.tags
}




data "aws_iam_policy_document" "em_dashboard_update_p1_permissions" {
  count = local.is-preproduction || local.is-production ? 1 : 0
  statement {
    sid     = "AllowAccessToTriggerUpdateP1API"
    effect  = "Allow"
    actions = ["execute-api:Invoke"]
    resources = [
      "${aws_api_gateway_rest_api.update_p1_export[0].execution_arn}/*",
      "${aws_api_gateway_rest_api.ops_api.execution_arn}/*/POST/add",
      "${aws_api_gateway_rest_api.ops_api.execution_arn}/*/POST/remove",
    ]
  }
  statement {
    sid       = "ListAccountAliasForEnvironmentClass"
    effect    = "Allow"
    actions   = ["iam:ListAccountAliases"]
    resources = ["*"]
  }
  statement {
    sid    = "ListAllBucketsForEnvironmentClass"
    effect = "Allow"
    actions = [
      "s3:ListAllMyBuckets",
      "s3:GetBucketLocation"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "em_dashboard_update_p1_permissions" {
  count       = local.is-preproduction || local.is-production ? 1 : 0
  name_prefix = "em_dashboard_update_p1_permissions"
  description = "Permissions for updating p1 export."
  policy      = data.aws_iam_policy_document.em_dashboard_update_p1_permissions[0].json
}

resource "aws_iam_role_policy_attachment" "em_dashboard_update_p1_permissions" {
  count      = local.is-preproduction || local.is-production ? 1 : 0
  policy_arn = aws_iam_policy.em_dashboard_update_p1_permissions[0].arn
  role       = module.emd_update_p1_cp_role[0].iam_role_name
}

resource "aws_lakeformation_permissions" "em_data_validation_db" {
  count       = local.is-test || local.is-production ? 1 : 0
  principal   = module.emd_validation_db_role[0].iam_role_arn
  permissions = ["DESCRIBE"]
  database {
    name = "validation${local.dbt_suffix}"
  }
}

resource "aws_lakeformation_permissions" "em_data_validation_table" {
  count       = local.is-test || local.is-production ? 1 : 0
  principal   = module.emd_validation_db_role[0].iam_role_arn
  permissions = ["DESCRIBE", "SELECT"]
  table {
    database_name = "validation${local.dbt_suffix}"
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "em_data_metrics_db" {
  count       = local.is-test || local.is-production ? 1 : 0
  principal   = module.emd_validation_db_role[0].iam_role_arn
  permissions = ["DESCRIBE"]
  database {
    name = "metrics${local.dbt_suffix}"
  }
}

resource "aws_lakeformation_permissions" "em_data_metrics_table" {
  count       = local.is-test || local.is-production ? 1 : 0
  principal   = module.emd_validation_db_role[0].iam_role_arn
  permissions = ["DESCRIBE", "SELECT"]
  table {
    database_name = "metrics${local.dbt_suffix}"
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "em_data_validation_s3" {
  count       = local.is-test || local.is-production ? 1 : 0
  principal   = module.emd_validation_db_role[0].iam_role_arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = module.s3-create-a-derived-table-bucket.bucket.arn
  }
}


resource "aws_iam_role_policy_attachment" "athena_access_em_data_validation" {
  count      = local.is-test || local.is-production ? 1 : 0
  policy_arn = aws_iam_policy.data_validation_athena_access.arn
  role       = module.emd_validation_db_role[0].iam_role_name
}

resource "aws_iam_role_policy_attachment" "athena_access_em_test_tags" {
  count      = local.is-development || local.is-test ? 1 : 0
  policy_arn = aws_iam_policy.data_validation_athena_access.arn
  role       = module.emd_test_tags_role[0].iam_role_name
}

resource "aws_lakeformation_permissions" "em_test_tags_db" {
  count       = local.is-development || local.is-test ? 1 : 0
  principal   = module.emd_test_tags_role[0].iam_role_arn
  permissions = ["DESCRIBE"]
  database {
    name = "staged_mdss${local.dbt_suffix}"
  }
}

resource "aws_lakeformation_permissions" "em_test_tags_table" {
  count       = local.is-development || local.is-test ? 1 : 0
  principal   = module.emd_test_tags_role[0].iam_role_arn
  permissions = ["DESCRIBE", "SELECT"]
  table {
    database_name = "staged_mdss${local.dbt_suffix}"
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "em_test_tags_s3" {
  count       = local.is-development || local.is-test ? 1 : 0
  principal   = module.emd_test_tags_role[0].iam_role_arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = module.s3-create-a-derived-table-bucket.bucket.arn
  }
}

data "aws_iam_policy_document" "em_data_validation_permissions" {
  statement {
    sid       = "ListAccountAliasForEnvironmentClass"
    effect    = "Allow"
    actions   = ["iam:ListAccountAliases"]
    resources = ["*"]
  }
  statement {
    sid    = "ListAllBucketsForEnvironmentClass"
    effect = "Allow"
    actions = [
      "s3:ListAllMyBuckets",
      "s3:GetBucketLocation"
    ]
    resources = ["*"]
  }
  statement {
    effect = "Allow"
    actions = [
      "glue:GetDatabases",
      "glue:GetDatabase",
      "glue:GetTables",
      "glue:GetTable",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:catalog",
    ]
  }
  statement {
    effect = "Allow"
    actions = [
      "glue:GetDatabase",
      "glue:GetTables",
      "glue:GetTable",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/validation${local.dbt_suffix}",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/metrics${local.dbt_suffix}",
    ]
  }
  statement {
    effect = "Allow"
    actions = [
      "glue:GetTables",
      "glue:GetTable",
      "glue:GetPartition",
      "glue:GetPartitions",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/validation${local.dbt_suffix}/*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/metrics${local.dbt_suffix}/*",
    ]
  }
}

data "aws_iam_policy_document" "em_data_api_permissions" {
  statement {
    sid       = "ListAccountAliasForEnvironmentClass"
    effect    = "Allow"
    actions   = ["iam:ListAccountAliases"]
    resources = ["*"]
  }

  statement {
    sid    = "ListAllBucketsForEnvironmentClass"
    effect = "Allow"
    actions = [
      "s3:ListAllMyBuckets",
      "s3:GetBucketLocation"
    ]
    resources = ["*"]
  }

  statement {
    effect = "Allow"
    actions = [
      "glue:GetDatabases",
      "glue:GetDatabase",
      "glue:GetTables",
      "glue:GetTable",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:catalog",
    ]
  }

  statement {
    effect = "Allow"
    actions = [
      "glue:GetDatabase",
      "glue:GetTables",
      "glue:GetTable",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/datamart${local.dbt_suffix}",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/data_insights${local.dbt_suffix}",
    ]
  }

  statement {
    effect = "Allow"
    actions = [
      "glue:GetTables",
      "glue:GetTable",
      "glue:GetPartition",
      "glue:GetPartitions",
    ]
    resources = [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/datamart${local.dbt_suffix}/order_dim",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/data_insights${local.dbt_suffix}/*",
    ]
  }
}

data "aws_iam_policy_document" "em_dashboard_ear_sar_permissions" {
  count = local.is-preproduction || local.is-production ? 1 : 0
  statement {
    sid     = "AllowAccessToTriggerEARSARAPI"
    effect  = "Allow"
    actions = ["execute-api:Invoke"]
    resources = [
      "arn:aws:execute-api:${data.aws_region.current.name}:${local.env_account_id}:${module.ears_sars_api[0].api_gateway_id}/*",
      "${aws_api_gateway_rest_api.ops_api.execution_arn}/v1/POST/ears-sars",
    ]
  }
  statement {
    sid       = "ListAccountAliasForEnvironmentClass"
    effect    = "Allow"
    actions   = ["iam:ListAccountAliases"]
    resources = ["*"]
  }
  statement {
    sid    = "ListAllBucketsForEnvironmentClass"
    effect = "Allow"
    actions = [
      "s3:ListAllMyBuckets",
      "s3:GetBucketLocation"
    ]
    resources = ["*"]
  }
}

resource "aws_iam_policy" "em_dashboard_ear_sar_permissions" {
  count       = local.is-preproduction || local.is-production ? 1 : 0
  name_prefix = "em_dashboard_ear_sar_permissions"
  description = "Permissions for ear sar tool."
  policy      = data.aws_iam_policy_document.em_dashboard_ear_sar_permissions[0].json
}

resource "aws_iam_role_policy_attachment" "em_dashboard_ear_sar_permissions" {
  count      = local.is-preproduction || local.is-production ? 1 : 0
  policy_arn = aws_iam_policy.em_dashboard_ear_sar_permissions[0].arn
  role       = module.emd_ears_sars_cp_role[0].iam_role_name
}

resource "aws_iam_policy" "em_data_validation_permissions" {
  count       = local.is-test || local.is-production ? 1 : 0
  name_prefix = "em_data_validation_permissions"
  description = "Permissions for environment class for emd tool."
  policy      = data.aws_iam_policy_document.em_data_validation_permissions.json
}

resource "aws_iam_role_policy_attachment" "em_data_validation_permissions" {
  count      = local.is-test || local.is-production ? 1 : 0
  policy_arn = aws_iam_policy.em_data_validation_permissions[0].arn
  role       = module.emd_validation_db_role[0].iam_role_name
}

resource "aws_iam_policy" "em_data_api_permissions" {
  count       = local.is-development || local.is-test ? 1 : 0
  name_prefix = "em_data_api_permissions"
  description = "Permissions for the Electronic Monitoring Data API."
  policy      = data.aws_iam_policy_document.em_data_api_permissions.json
}

resource "aws_iam_role_policy_attachment" "standard_athena_access_em_data_api" {
  count      = local.is-test ? 1 : 0
  policy_arn = aws_iam_policy.standard_athena_access.arn
  role       = module.emd_data_api_role[0].iam_role_name
}

resource "aws_iam_role_policy_attachment" "em_data_api_permissions" {
  count      = local.is-test ? 1 : 0
  policy_arn = aws_iam_policy.em_data_api_permissions[0].arn
  role       = module.emd_data_api_role[0].iam_role_name
}


module "emdi_trail_maps_role" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role"
  version = "6.12.0"

  trusted_role_arns = flatten([
    data.aws_iam_roles.mod_plat_roles.arns,
    local.emdi_cp_roles,
  ])

  create_role       = true
  role_requires_mfa = false

  role_name = "emdi_read_emds_data_${local.environment_shorthand}"

  tags = local.tags
}


resource "aws_lakeformation_permissions" "emdi_fms_db" {
  count       = local.is-development ? 1 : 0
  principal   = module.emdi_trail_maps_role.iam_role_arn
  permissions = ["DESCRIBE"]
  database {
    name = "serco_fms_curated${local.dbt_suffix}"
  }
}

resource "aws_lakeformation_permissions" "emdi_fms_tables" {
  count       = local.is-development ? 1 : 0
  principal   = module.emdi_trail_maps_role.iam_role_arn
  permissions = ["SELECT", "DESCRIBE"]
  table {
    database_name = "serco_fms_curated${local.dbt_suffix}"
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "emdi_mdss_db" {
  count       = local.is-development || local.is-test ? 1 : 0
  principal   = module.emdi_trail_maps_role.iam_role_arn
  permissions = ["DESCRIBE"]
  database {
    name = "staged_mdss${local.dbt_suffix}"
  }
}

resource "aws_lakeformation_permissions" "emdi_mdss_tables" {
  count       = local.is-development || local.is-test ? 1 : 0
  principal   = module.emdi_trail_maps_role.iam_role_arn
  permissions = ["SELECT", "DESCRIBE"]
  table {
    database_name = "staged_mdss${local.dbt_suffix}"
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "emdi_di_db" {
  principal   = module.emdi_trail_maps_role.iam_role_arn
  permissions = ["DESCRIBE"]
  database {
    name = "data_insights${local.dbt_suffix}"
  }
}

resource "aws_lakeformation_permissions" "emdi_di_tables" {
  principal   = module.emdi_trail_maps_role.iam_role_arn
  permissions = ["SELECT", "DESCRIBE"]
  table {
    database_name = "data_insights${local.dbt_suffix}"
    wildcard      = true
  }
}


resource "aws_iam_role_policy_attachment" "standard_athena_access_emdi" {
  policy_arn = aws_iam_policy.standard_athena_access.arn
  role       = module.emdi_trail_maps_role.iam_role_name
}


resource "aws_iam_role_policy_attachment" "emdi_glue_access" {
  policy_arn = aws_iam_policy.emac_di_permissions.arn
  role       = module.emdi_trail_maps_role.iam_role_name
}


module "cmt_front_end_assumable_role" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role"
  version = "6.12.0"

  trusted_role_arns = flatten([
    local.resolved-cloud-platform-iam-roles,
    data.aws_iam_roles.mod_plat_roles.arns
  ])

  create_role       = true
  role_requires_mfa = false

  role_name = "cmt_read_emds_data_${local.environment_shorthand}"

  tags = local.tags
}

module "acquisitive_crime_assumable_role" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role"
  version = "6.12.0"

  trusted_role_arns = flatten([
    data.aws_iam_roles.mod_plat_roles.arns,
    local.ac_cloud_platform_iam_roles,
  ])

  create_role       = true
  role_requires_mfa = false

  role_name = "ac_read_emds_data_${local.environment_shorthand}"

  tags = local.tags
}

module "specials_cmt_front_end_assumable_role" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role"
  version = "6.12.0"

  trusted_role_arns = flatten([
    local.resolved-cloud-platform-iam-roles,
    data.aws_iam_roles.mod_plat_roles.arns
  ])

  create_role       = true
  role_requires_mfa = false

  role_name = "specials_cmt_read_emds_data_${local.environment_shorthand}"

  tags = local.tags
}

# module "share_data_marts" {
#   source = "./modules/lakeformation_w_data_filter"

#   count         = local.is-development ? 0 : local.is-preproduction ? 0 : 1
#   table_filters = local.table_filters
#   database_name = "historic_api_mart"
#   extra_arns = [
#     try(one(data.aws_iam_roles.mod_plat_roles.arns)),
#     data.aws_iam_role.github_actions_role.arn,
#     data.aws_iam_session_context.current.issuer_arn
#   ]
#   data_bucket_lf_resources = toset([aws_lakeformation_resource.data_bucket.arn])
#   role_arn                = module.cmt_front_end_assumable_role.iam_role_arn
# }

# module "share_specials_data_marts" {
#   source = "./modules/lakeformation_w_data_filter"

#   count         = local.is-development ? 0 : local.is-preproduction ? 0 : 1
#   table_filters = local.specials_table_filters
#   database_name = "historic_api_mart"
#   extra_arns = [
#     try(one(data.aws_iam_roles.mod_plat_roles.arns)),
#     data.aws_iam_role.github_actions_role.arn,
#     data.aws_iam_session_context.current.issuer_arn
#   ]
#   data_bucket_lf_resources = toset([aws_lakeformation_resource.data_bucket.arn])
#   role_arn                = module.specials_cmt_front_end_assumable_role.iam_role_arn
# }

resource "aws_lakeformation_permissions" "ac_allied_db" {
  count       = local.is-development ? 1 : 0
  principal   = module.acquisitive_crime_assumable_role.iam_role_arn
  permissions = ["DESCRIBE"]
  database {
    name = "allied_mdss_${local.environment_shorthand}"
  }
}

resource "aws_lakeformation_permissions" "ac_allied_tables" {
  count       = local.is-development ? 1 : 0
  principal   = module.acquisitive_crime_assumable_role.iam_role_arn
  permissions = ["SELECT", "DESCRIBE"]
  table {
    database_name = "allied_mdss_${local.environment_shorthand}"
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "ac_fms_db" {
  count       = local.is-development ? 1 : 0
  principal   = module.acquisitive_crime_assumable_role.iam_role_arn
  permissions = ["DESCRIBE"]
  database {
    name = "serco_fms_${local.environment_shorthand}"
  }
}

resource "aws_lakeformation_permissions" "ac_fms_tables" {
  count       = local.is-development ? 1 : 0
  principal   = module.acquisitive_crime_assumable_role.iam_role_arn
  permissions = ["SELECT", "DESCRIBE"]
  table {
    database_name = "serco_fms_${local.environment_shorthand}"
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "ac_derived_db" {
  principal   = module.acquisitive_crime_assumable_role.iam_role_arn
  permissions = ["DESCRIBE"]
  database {
    name = "acquisitive_crime${local.dbt_suffix}"
  }
}

resource "aws_lakeformation_permissions" "ac_derived_tables" {
  principal   = module.acquisitive_crime_assumable_role.iam_role_arn
  permissions = ["SELECT", "DESCRIBE"]
  table {
    database_name = "acquisitive_crime${local.dbt_suffix}"
    wildcard      = true
  }
}


data "aws_iam_policy_document" "validation_athena_access" {
  statement {
    actions = [
      "athena:GetDataCatalog",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:GetWorkGroup",
      "athena:StartQueryExecution",
      "athena:StopQueryExecution",
      "athena:CreatePreparedStatement",
      "athena:UpdatePreparedStatement",
      "athena:GetPreparedStatement",
      "athena:ListPreparedStatements",
      "athena:DeletePreparedStatement",
    ]
    resources = [aws_athena_workgroup.data_validation_db.arn]
  }
  statement {
    actions   = ["athena:ListWorkGroups"]
    resources = ["*"]
  }
  statement {
    actions   = ["lakeformation:GetDataAccess"]
    resources = ["*"]
  }
  statement {
    actions = [
      "s3:GetBucketLocation",
      "s3:ListBucket",
      "s3:ListBucketMultipartUploads",
      "s3:ListMultipartUploadParts"
    ]
    resources = [module.s3-athena-bucket.bucket.arn]
  }
  statement {
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
      "s3:ListBucketMultipartUploads",
      "s3:ListMultipartUploadParts"
    ]
    resources = ["${module.s3-athena-bucket.bucket.arn}/output/data_validation/*"]
  }
}



data "aws_iam_policy_document" "standard_athena_access" {
  statement {
    actions = [
      "athena:GetDataCatalog",
      "athena:GetQueryExecution",
      "athena:GetQueryResults",
      "athena:GetWorkGroup",
      "athena:StartQueryExecution",
      "athena:StopQueryExecution",
      "athena:CreatePreparedStatement",
      "athena:UpdatePreparedStatement",
      "athena:GetPreparedStatement",
      "athena:ListPreparedStatements",
      "athena:DeletePreparedStatement",
    ]
    resources = [
      "arn:aws:athena:${data.aws_region.current.name}:${local.env_account_id}:*/*"
    ]
  }
  statement {
    actions   = ["athena:ListWorkGroups"]
    resources = ["*"]
  }
  statement {
    actions   = ["lakeformation:GetDataAccess"]
    resources = ["*"]
  }
  statement {
    actions = [
      "s3:GetBucketLocation",
      "s3:ListBucket",
      "s3:ListBucketMultipartUploads",
      "s3:ListMultipartUploadParts"
    ]
    resources = [module.s3-athena-bucket.bucket.arn]
  }
  statement {
    actions = [
      "s3:GetObject",
      "s3:PutObject",
      "s3:DeleteObject",
      "s3:ListBucket",
      "s3:ListBucketMultipartUploads",
      "s3:ListMultipartUploadParts"
    ]
    resources = ["${module.s3-athena-bucket.bucket.arn}/*"]
  }
}

data "aws_iam_policy_document" "cmt_permissions" {
  statement {
    effect = "Allow"
    actions = [
      "glue:GetDatabases",
      "glue:GetDatabase",
      "glue:GetTables",
      "glue:GetTable"
    ]
    resources = local.cmt_glue_arns
  }
  statement {
    effect  = "Allow"
    actions = ["execute-api:Invoke"]
    resources = [
      "arn:aws:execute-api:${data.aws_region.current.name}:${local.env_account_id}:${module.get_zipped_file_api_api.api_gateway_id}/*",
      "${aws_api_gateway_rest_api.ops_api.execution_arn}/*/POST/zip-file",
    ]
  }
}


resource "aws_iam_policy" "data_validation_athena_access" {
  name_prefix = "athena_access_data_validation_db"
  description = "Data Validation DB permissions for Athena"
  policy      = data.aws_iam_policy_document.validation_athena_access.json
}

data "aws_iam_policy_document" "emac_di_permissions" {
  statement {
    effect = "Allow"
    actions = [
      "glue:GetDatabases",
      "glue:GetDatabase",
      "glue:GetTables",
      "glue:GetTable",
    ]
    resources = ["arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:catalog"]
  }
  statement {
    effect = "Allow"
    actions = [
      "glue:GetDatabase",
      "glue:GetTables",
      "glue:GetTable",
    ]
    resources = local.is-development || local.is-test ? [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/serco_fms*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/allied_mdss*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/serco_fms_curated*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/staged_mdss*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/acquisitive_crime*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/data_insights*",
      ] : local.is-preproduction || local.is-production ? [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/acquisitive_crime*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:database/data_insights*",
    ] : []
  }
  statement {
    effect = "Allow"
    actions = [
      "glue:GetTables",
      "glue:GetTable",
    ]
    resources = local.is-development || local.is-test ? [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/serco_fms*/*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/allied_mdss*/*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/serco_fms_curated*/*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/staged_mdss*/*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/acquisitive_crime*/*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/data_insights*/*",
      ] : local.is-preproduction || local.is-production ? [
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/acquisitive_crime*/*",
      "arn:aws:glue:${data.aws_region.current.name}:${local.env_account_id}:table/data_insights*/*",
    ] : []
  }
}

resource "aws_iam_policy" "standard_athena_access" {
  name_prefix = "standard_athena_access"
  description = "Standard permissions for Athena"
  policy      = data.aws_iam_policy_document.standard_athena_access.json
}

resource "aws_iam_policy" "cmt_specific_access" {
  name_prefix = "cmt_specific_access"
  description = "Access to the Glue tables and APIs required by CMT."
  policy      = data.aws_iam_policy_document.cmt_permissions.json
}

resource "aws_iam_policy" "emac_di_permissions" {
  name_prefix = "emac_di_permissions"
  description = "Access to the Glue tables required by Acquisitive Crime."
  policy      = data.aws_iam_policy_document.emac_di_permissions.json
}

resource "aws_iam_role_policy_attachment" "standard_athena_access" {
  policy_arn = aws_iam_policy.standard_athena_access.arn
  role       = module.cmt_front_end_assumable_role.iam_role_name
}

resource "aws_iam_role_policy_attachment" "cmt_specific_access" {
  policy_arn = aws_iam_policy.cmt_specific_access.arn
  role       = module.cmt_front_end_assumable_role.iam_role_name
}


resource "aws_iam_role_policy_attachment" "specials_role_standard_athena_access" {
  policy_arn = aws_iam_policy.standard_athena_access.arn
  role       = module.specials_cmt_front_end_assumable_role.iam_role_name
}

resource "aws_iam_role_policy_attachment" "standard_athena_access_ac" {
  policy_arn = aws_iam_policy.standard_athena_access.arn
  role       = module.acquisitive_crime_assumable_role.iam_role_name
}

resource "aws_iam_role_policy_attachment" "ac_specific_access" {
  policy_arn = aws_iam_policy.emac_di_permissions.arn
  role       = module.acquisitive_crime_assumable_role.iam_role_name
}

data "aws_iam_policy_document" "ac_readiness_health_invoke" {
  statement {
    sid    = "InvokeAcReadinessHealth"
    effect = "Allow"
    actions = [
      "execute-api:Invoke",
    ]
    resources = [
      "${aws_api_gateway_rest_api.ops_api.execution_arn}/*/GET/health/acquisitive_crime",
    ]
  }
}

resource "aws_iam_policy" "ac_readiness_health_invoke" {
  name   = "ac_readiness_health_invoke_${local.environment_shorthand}"
  policy = data.aws_iam_policy_document.ac_readiness_health_invoke.json
}

resource "aws_iam_role_policy_attachment" "ac_readiness_health_invoke" {
  policy_arn = aws_iam_policy.ac_readiness_health_invoke.arn
  role       = module.acquisitive_crime_assumable_role.iam_role_name
}

module "data_api_role" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions
  source  = "terraform-aws-modules/iam/aws//modules/iam-assumable-role"
  version = "6.12.0"

  trusted_role_arns = flatten([
    data.aws_iam_roles.mod_plat_roles.arns,
    local.emd_api_role,
  ])

  create_role       = true
  role_requires_mfa = false

  role_name = "em_read_emds_data_${local.environment_shorthand}"

  tags = local.tags
}

resource "aws_iam_role_policy_attachment" "standard_athena_access_api" {
  policy_arn = aws_iam_policy.standard_athena_access.arn
  role       = module.data_api_role.iam_role_name
}

resource "aws_iam_role_policy_attachment" "database_access_api" {
  count      = local.is-development ? 1 : 0
  policy_arn = aws_iam_policy.em_data_api_permissions[0].arn
  role       = module.data_api_role.iam_role_name
}


resource "aws_lakeformation_permissions" "em_api_db" {
  principal   = module.data_api_role.iam_role_arn
  permissions = ["DESCRIBE"]
  database {
    name = "data_insights${local.dbt_suffix}"
  }
}

resource "aws_lakeformation_permissions" "em_api_tables" {
  principal   = module.data_api_role.iam_role_arn
  permissions = ["SELECT", "DESCRIBE"]
  table {
    database_name = "data_insights${local.dbt_suffix}"
    wildcard      = true
  }
}

resource "aws_lakeformation_permissions" "em_data_api_s3" {
  principal   = module.data_api_role.iam_role_arn
  permissions = ["DATA_LOCATION_ACCESS"]
  data_location {
    arn = module.s3-create-a-derived-table-bucket.bucket.arn
  }
}
