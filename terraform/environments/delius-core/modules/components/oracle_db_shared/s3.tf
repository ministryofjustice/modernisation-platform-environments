#trivy:ignore:AVD-AWS-0345
data "aws_iam_policy_document" "s3_bucket_oracledb_backups" {
  #checkov:skip=CKV_AWS_108 "ignore"
  #checkov:skip=CKV_AWS_111 "ignore"
  #checkov:skip=CKV_AWS_356 "ignore"
  count   = length(lookup(local.oracle_duplicate_map[var.env_name], "targets", [])) > 0 ? 1 : 0
  version = "2012-10-17"

  dynamic "statement" {
    for_each = local.oracle_duplicate_map[var.env_name]["targets"]
    content {
      sid    = "OracleBackupAccess${title(statement.value.environment)}"
      effect = "Allow"
      actions = [
        "s3:ListBucket",
        "s3:GetObject",
        "s3:GetObjectVersion",
        "s3:GetBucketLocation"
      ]
      resources = [
        module.s3_bucket_oracledb_backups.bucket.arn,
        "${module.s3_bucket_oracledb_backups.bucket.arn}/*"
      ]

      principals {
        type        = "AWS"
        identifiers = ["arn:aws:iam::${statement.value.account_id}:role/instance-role-${var.account_info.application_name}-${statement.value.environment}-${var.db_suffix}-1"]
      }
    }
  }

}

module "s3_bucket_oracledb_backups" {
  source              = "github.com/ministryofjustice/modernisation-platform-terraform-s3-bucket?ref=9facf9fc8f8b8e3f93ffbda822028534b9a75399" # v9.0.0
  bucket_name         = local.oracle_backup_bucket_prefix
  versioning_enabled  = true
  ownership_controls  = "BucketOwnerEnforced"
  replication_enabled = false
  custom_kms_key      = var.account_config.kms_keys.general_shared
  bucket_policy = try([data.aws_iam_policy_document.s3_bucket_oracledb_backups[0].json], [
    "{}"
  ])

  providers = {
    aws.bucket-replication = aws.bucket-replication
  }

  lifecycle_rule = [
    {
      id      = "main"
      enabled = "Enabled"
      prefix  = ""

      tags = {
        rule      = "log"
        autoclean = "true"
      }

      transition = try(var.db_backup_config.transition, [])

      expiration = {
        days = var.db_backup_config.expire_current_after_days
      }

      noncurrent_version_expiration = {
        days = var.db_backup_config.expire_noncurrent_after_days
      }

    }
  ]

  tags = var.tags
}

resource "aws_s3_bucket_object_lock_configuration" "oracledb_backup_lock_configuration" {
  count  = try(var.db_backup_config.object_lock_days, null) != null && try(var.db_backup_config.object_lock_days, 0) > 0 ? 1 : 0
  bucket = module.s3_bucket_oracledb_backups.bucket.id

  rule {
    default_retention {
      mode = "COMPLIANCE"
      days = var.db_backup_config.object_lock_days
    }
  }
}

#trivy:ignore:AVD-AWS-0345
data "aws_iam_policy_document" "oracledb_backup_bucket_access" {
  #checkov:skip=CKV_AWS_108 "ignore"
  #checkov:skip=CKV_AWS_111 "ignore"
  #checkov:skip=CKV_AWS_356 "ignore"

  statement {
    sid    = "allowAccessToOracleDbBackupBucket"
    effect = "Allow"
    actions = [
      "s3:*"
    ]
    resources = [
      module.s3_bucket_oracledb_backups.bucket.arn,
      "${module.s3_bucket_oracledb_backups.bucket.arn}/*"
    ]
  }

  statement {
    sid    = "allowAccessToOracleDbBackupInventoryBucket"
    effect = "Allow"
    actions = [
      "s3:Get*",
      "s3:List*"
    ]
    resources = [
      module.s3_bucket_oracledb_backups_inventory.bucket.arn,
      "${module.s3_bucket_oracledb_backups_inventory.bucket.arn}/*"
    ]
  }

  statement {
    sid    = "AllowAccessToLegacyS3OracleBackups"
    effect = "Allow"
    actions = var.environment_config.migration_environment_full_name == "del-prod" ? ["s3:*"] : [
      "s3:Get*",
      "s3:List*"
    ]
    resources = [
      "arn:aws:s3:::eu-west-2-${var.environment_config.migration_environment_full_name == "del-training" ? "dt-training" : var.environment_config.migration_environment_full_name}-oracledb-backups",
      "arn:aws:s3:::eu-west-2-${var.environment_config.migration_environment_full_name == "del-training" ? "dt-training" : var.environment_config.migration_environment_full_name}-oracledb-backups/*"
    ]
  }

  statement {
    sid    = "listAllBuckets"
    effect = "Allow"
    actions = [
      "s3:ListAllMyBuckets",
      "s3:GetBucketLocation"
    ]
    resources = [
      "arn:aws:s3:::*"
    ]
  }

  dynamic "statement" {
    for_each = var.deploy_oracle_stats == true ? [1] : []
    content {
      sid    = "allowAccessToOracleStatisticsBucket"
      effect = "Allow"
      actions = [
        "s3:*"
      ]
      resources = [
        module.s3_bucket_oracle_statistics[0].bucket.arn,
        "${module.s3_bucket_oracle_statistics[0].bucket.arn}/*"
      ]
    }
  }

  dynamic "statement" {
    for_each = var.deploy_oracle_rat == true ? [1] : []
    content {
      sid    = "allowAccessToOracleRatCaptureBucket"
      effect = "Allow"
      actions = [
        "s3:*"
      ]
      resources = [
        module.s3_bucket_oracle_rat_capture[0].bucket.arn,
        "${module.s3_bucket_oracle_rat_capture[0].bucket.arn}/*"
      ]
    }
  }

}


data "aws_iam_policy_document" "oracle_remote_statistics_bucket_access" {
  count = length(lookup(local.oracle_statistics_map[var.env_name], "sources", [])) > 0 ? 1 : 0

  dynamic "statement" {
    for_each = local.oracle_statistics_map[var.env_name]["sources"]
    content {
      sid    = "allowAccessToListOracleStatistics${title(statement.value.environment)}Bucket"
      effect = "Allow"
      actions = [
        "s3:ListBucket"
      ]
      resources = ["arn:aws:s3:::${var.account_info.application_name}-${statement.value.environment}-oracle-${var.db_suffix}-statistics-backup-data"]
    }
  }

  dynamic "statement" {
    for_each = local.oracle_statistics_map[var.env_name]["sources"]
    content {
      sid    = "allowAccessToOracleStatistics${title(statement.value.environment)}BucketObjects"
      effect = "Allow"
      actions = [
        "s3:PutObjectAcl",
        "s3:PutObject",
        "s3:GetObjectTagging",
        "s3:GetObject"
      ]
      resources = ["arn:aws:s3:::${var.account_info.application_name}-${statement.value.environment}-oracle-${var.db_suffix}-statistics-backup-data/*"]
    }
  }
}

data "aws_iam_policy_document" "oracle_remote_rat_capture_bucket_access" {
  count = (length(lookup(local.oracle_rat_capture_map[var.env_name], "sources", [])) > 0) && var.deploy_oracle_rat ? 1 : 0

  dynamic "statement" {
    for_each = local.oracle_rat_capture_map[var.env_name]["sources"]
    content {
      sid    = "allowAccessToListOracleRatCapture${title(statement.value.environment)}Bucket"
      effect = "Allow"
      actions = [
        "s3:ListBucket"
      ]
      resources = ["arn:aws:s3:::${var.account_info.application_name}-${statement.value.environment}-oracle-${var.db_suffix}-rat-capture"]
    }
  }

  dynamic "statement" {
    for_each = local.oracle_rat_capture_map[var.env_name]["sources"]
    content {
      sid    = "allowAccessToOracleRatCapture${title(statement.value.environment)}BucketObjects"
      effect = "Allow"
      actions = [
        "s3:PutObjectAcl",
        "s3:PutObject",
        "s3:GetObjectTagging",
        "s3:GetObject"
      ]
      resources = ["arn:aws:s3:::${var.account_info.application_name}-${statement.value.environment}-oracle-${var.db_suffix}-rat-capture/*"]
    }
  }
}

data "aws_iam_policy_document" "oracledb_remote_backup_bucket_access" {
  #checkov:skip=CKV_AWS_108 "ignore"
  #checkov:skip=CKV_AWS_111 "ignore"
  #checkov:skip=CKV_AWS_356 "ignore"
  count = length(lookup(local.oracle_duplicate_map[var.env_name], "sources", [])) > 0 ? 1 : 0

  dynamic "statement" {
    for_each = local.oracle_duplicate_map[var.env_name]["sources"]
    content {
      sid    = "allowAccessToOracleDb${title(statement.value.environment)}Bucket"
      effect = "Allow"
      actions = [
        "s3:ListBucket",
        "s3:GetObject",
        "s3:GetObjectVersion",
        "s3:GetBucketLocation"
      ]
      resources = [
        "arn:aws:s3:::${replace(local.oracle_backup_bucket_prefix, var.env_name, statement.value.environment)}",
        "arn:aws:s3:::${replace(local.oracle_backup_bucket_prefix, var.env_name, statement.value.environment)}/*"
      ]
    }
  }
}

#trivy:ignore:AVD-AWS-0345
data "aws_iam_policy_document" "combined" {
  source_policy_documents = compact([
    try(data.aws_iam_policy_document.oracledb_backup_bucket_access.json, null),
    try(data.aws_iam_policy_document.oracle_remote_statistics_bucket_access[0].json, null),
    try(data.aws_iam_policy_document.oracle_remote_rat_capture_bucket_access[0].json, null),
    try(data.aws_iam_policy_document.oracledb_remote_backup_bucket_access[0].json, null),
    try(data.aws_iam_policy_document.db_uplift_bucket_access[0].json, null)
  ])
}

resource "aws_iam_policy" "oracledb_backup_bucket_access" {

  name        = "${var.env_name}-oracle-${var.db_suffix}-backup-bucket-access"
  description = "Allow access to Oracle DB Backup Bucket"
  policy      = data.aws_iam_policy_document.combined.json
}

module "s3_bucket_oracledb_backups_inventory" {
  source              = "github.com/ministryofjustice/modernisation-platform-terraform-s3-bucket?ref=9facf9fc8f8b8e3f93ffbda822028534b9a75399" # v9.0.0
  bucket_name         = "${local.oracle_backup_bucket_prefix}-inventory"
  versioning_enabled  = false
  ownership_controls  = "BucketOwnerEnforced"
  replication_enabled = false
  custom_kms_key      = var.account_config.kms_keys.general_shared
  bucket_policy       = [data.aws_iam_policy_document.oracledb_backups_inventory.json]

  providers = {
    aws.bucket-replication = aws.bucket-replication
  }

  # Lifecycle Rules for the Backup Inventory should match those of the Backup it is tracking
  lifecycle_rule = [
    {
      id      = "main"
      enabled = "Enabled"
      prefix  = ""

      tags = {
        rule      = "log"
        autoclean = "true"
      }

      transition = try(var.db_backup_config.transition, [])

      expiration = {
        days = var.db_backup_config.expire_current_after_days
      }

      noncurrent_version_expiration = {
        days = var.db_backup_config.expire_noncurrent_after_days
      }

    }
  ]

  tags = var.tags
}

data "aws_iam_policy_document" "oracledb_backups_inventory" {
  version = "2012-10-17"

  statement {
    sid       = "InventoryPolicy"
    effect    = "Allow"
    actions   = ["s3:PutObject"]
    resources = ["${module.s3_bucket_oracledb_backups_inventory.bucket.arn}/*"]

    condition {
      test     = "StringEquals"
      variable = "aws:SourceAccount"
      values   = [var.account_info.id]
    }

    condition {
      test     = "StringEquals"
      variable = "s3:x-amz-acl"
      values   = ["bucket-owner-full-control"]
    }

    condition {
      test     = "ArnLike"
      variable = "aws:SourceArn"
      values   = [module.s3_bucket_oracledb_backups.bucket.arn]
    }

    principals {
      type        = "Service"
      identifiers = ["s3.amazonaws.com"]
    }
  }
}

resource "aws_s3_bucket_inventory" "oracledb_backup_pieces" {

  bucket = module.s3_bucket_oracledb_backups.bucket.id
  name   = "${var.account_info.application_name}-${var.env_name}-oracle-${var.db_suffix}-backup-pieces"

  included_object_versions = "Current"

  optional_fields = ["Size", "LastModifiedDate"]

  schedule {
    frequency = "Daily"
  }

  destination {
    bucket {
      format     = "CSV"
      bucket_arn = module.s3_bucket_oracledb_backups_inventory.bucket.arn
    }
  }
}

# Bucket for storing Oracle Statistics Backup Dump Files

data "aws_iam_policy_document" "s3_bucket_oracle_statistics" {
  count   = (length(lookup(local.oracle_statistics_map[var.env_name], "targets", [])) > 0) && var.deploy_oracle_stats ? 1 : 0
  version = "2012-10-17"

  dynamic "statement" {
    for_each = local.oracle_statistics_map[var.env_name]["targets"]
    content {
      sid       = "OracleStatisticsListPolicy${title(statement.value.environment)}"
      effect    = "Allow"
      actions   = ["s3:ListBucket"]
      resources = [module.s3_bucket_oracle_statistics[0].bucket.arn]

      principals {
        type        = "AWS"
        identifiers = ["arn:aws:iam::${statement.value.account_id}:role/instance-role-${var.account_info.application_name}-${statement.value.environment}-${var.db_suffix}-1"]
      }
    }
  }

  dynamic "statement" {
    for_each = local.oracle_statistics_map[var.env_name]["targets"]
    content {
      sid    = "OracleStatisticsObjectPolicy${title(statement.value.environment)}"
      effect = "Allow"
      actions = [
        "s3:PutObjectAcl",
        "s3:PutObject",
        "s3:GetObjectTagging",
        "s3:GetObject"
      ]
      resources = ["${module.s3_bucket_oracle_statistics[0].bucket.arn}/*"]

      principals {
        type        = "AWS"
        identifiers = ["arn:aws:iam::${statement.value.account_id}:role/instance-role-${var.account_info.application_name}-${statement.value.environment}-${var.db_suffix}-1"]
      }
    }
  }
}

module "s3_bucket_oracle_statistics" {
  count = var.deploy_oracle_stats ? 1 : 0

  source              = "github.com/ministryofjustice/modernisation-platform-terraform-s3-bucket?ref=9facf9fc8f8b8e3f93ffbda822028534b9a75399" # v9.0.0
  bucket_name         = "${var.account_info.application_name}-${var.env_name}-oracle-${var.db_suffix}-statistics-backup-data"
  versioning_enabled  = false
  ownership_controls  = "BucketOwnerEnforced"
  replication_enabled = false
  custom_kms_key      = var.account_config.kms_keys.general_shared
  bucket_policy = try([data.aws_iam_policy_document.s3_bucket_oracle_statistics[0].json], [
    "{}"
  ])
  providers = {
    aws.bucket-replication = aws.bucket-replication
  }

  lifecycle_rule = [
    {
      id      = "main"
      enabled = "Enabled"
      prefix  = ""

      tags = {
        rule      = "log"
        autoclean = "true"
      }

      transition = try(var.db_backup_config.transition, [])

      expiration = {
        days = var.db_backup_config.expire_current_after_days
      }

      noncurrent_version_expiration = {
        days = var.db_backup_config.expire_noncurrent_after_days
      }

    }
  ]

  tags = var.tags
}

data "aws_iam_policy_document" "s3_bucket_oracle_rat_capture" {
  count   = (length(lookup(local.oracle_rat_capture_map[var.env_name], "targets", [])) > 0) && var.deploy_oracle_rat ? 1 : 0
  version = "2012-10-17"

  dynamic "statement" {
    for_each = local.oracle_rat_capture_map[var.env_name]["targets"]
    content {
      sid       = "OracleRatCaptureListPolicy${title(statement.value.environment)}"
      effect    = "Allow"
      actions   = ["s3:ListBucket"]
      resources = [module.s3_bucket_oracle_rat_capture[0].bucket.arn]

      principals {
        type        = "AWS"
        identifiers = ["arn:aws:iam::${statement.value.account_id}:role/instance-role-${var.account_info.application_name}-${statement.value.environment}-${var.db_suffix}-1"]
      }
    }
  }

  dynamic "statement" {
    for_each = local.oracle_rat_capture_map[var.env_name]["targets"]
    content {
      sid    = "OracleRatCaptureObjectPolicy${title(statement.value.environment)}"
      effect = "Allow"
      actions = [
        "s3:PutObjectAcl",
        "s3:PutObject",
        "s3:GetObjectTagging",
        "s3:GetObject"
      ]
      resources = ["${module.s3_bucket_oracle_rat_capture[0].bucket.arn}/*"]

      principals {
        type        = "AWS"
        identifiers = ["arn:aws:iam::${statement.value.account_id}:role/instance-role-${var.account_info.application_name}-${statement.value.environment}-${var.db_suffix}-1"]
      }
    }
  }
}

module "s3_bucket_oracle_rat_capture" {
  #checkov:skip=CKV_TF_1 "ignore"
  count = var.deploy_oracle_rat ? 1 : 0

  source              = "github.com/ministryofjustice/modernisation-platform-terraform-s3-bucket?ref=v9.0.0"
  bucket_name         = "${var.account_info.application_name}-${var.env_name}${var.env_name == "training" ? "-production" : ""}-oracle-${var.db_suffix}-rat-capture"
  versioning_enabled  = false
  ownership_controls  = "BucketOwnerEnforced"
  replication_enabled = false
  custom_kms_key      = var.account_config.kms_keys.general_shared
  bucket_policy = try([data.aws_iam_policy_document.s3_bucket_oracle_rat_capture[0].json], [
    "{}"
  ])
  providers = {
    aws.bucket-replication = aws.bucket-replication
  }

  lifecycle_rule = [
    {
      id      = "main"
      enabled = "Enabled"
      prefix  = ""

      tags = {
        rule      = "log"
        autoclean = "true"
      }

      transition = try(var.db_backup_config.transition, [])

      expiration = {
        days = var.db_backup_config.expire_current_after_days
      }

      noncurrent_version_expiration = {
        days = var.db_backup_config.expire_noncurrent_after_days
      }

    }
  ]

  tags = var.tags
}

module "s3_bucket_db_uplift" {
  count  = contains(["delius-mis"], var.app_name) ? 0 : 1
  source = "github.com/ministryofjustice/modernisation-platform-terraform-s3-bucket?ref=9facf9fc8f8b8e3f93ffbda822028534b9a75399" # v9.0.0

  providers = {
    aws.bucket-replication = aws.bucket-replication
  }

  bucket_name = "${var.app_name}-${var.env_name}-db-uplift"

  tags = var.tags
}

data "aws_iam_policy_document" "db_uplift_bucket_access" {
  count = contains(["delius-mis"], var.app_name) ? 0 : 1
  statement {
    sid    = "allowAccessToUpliftBucket"
    effect = "Allow"
    actions = [
      "s3:Get*",
      "s3:List*",
      "s3:PutObject"
    ]
    resources = [
      module.s3_bucket_db_uplift[0].bucket.arn,
      "${module.s3_bucket_db_uplift[0].bucket.arn}/*"
    ]
  }
}
