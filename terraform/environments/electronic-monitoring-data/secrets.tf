locals {
  account_id_placeholder = "placeholder"
}

resource "aws_secretsmanager_secret" "allied_account_id" {
  #checkov:skip=CKV2_AWS_57: “Ignore - Ensure Secrets Manager secrets should have automatic rotation enabled"
  #checkov:skip=CKV_AWS_149: "Ensure that Secrets Manager secret is encrypted using KMS CMK"
  name                    = "account_ids/allied"
  recovery_window_in_days = 0

  tags = merge(
    local.tags
  )
}

resource "aws_secretsmanager_secret_version" "allied_account_id" {
  secret_id     = aws_secretsmanager_secret.allied_account_id.id
  secret_string = jsonencode(local.account_id_placeholder)

  lifecycle {
    ignore_changes = [secret_string, ]
  }

  depends_on = [aws_secretsmanager_secret.allied_account_id]
}

resource "aws_secretsmanager_secret" "home_office_account_id" {
  count = local.is-production || local.is-test ? 1 : 0
  #checkov:skip=CKV2_AWS_57: “Ignore - Ensure Secrets Manager secrets should have automatic rotation enabled"
  #checkov:skip=CKV_AWS_149: "Ensure that Secrets Manager secret is encrypted using KMS CMK"
  name                    = "account_ids/home_office"
  recovery_window_in_days = 0

  tags = merge(
    local.tags
  )
  lifecycle {
    ignore_changes = [
      tags
    ]
  }
}

resource "aws_secretsmanager_secret_version" "home_office_account_id" {
  count         = local.is-production ? 1 : 0
  secret_id     = aws_secretsmanager_secret.home_office_account_id[0].id
  secret_string = jsonencode(local.account_id_placeholder)

  lifecycle {
    ignore_changes = [secret_string, ]
  }

  depends_on = [aws_secretsmanager_secret.home_office_account_id[0]]
}

module "cross_account_details" {
  count  = local.is-preproduction || local.is-test || local.is-production ? 1 : 0
  source = "terraform-aws-modules/secrets-manager/aws"

  name_prefix             = "cross_account_details"
  description             = "Details for cross account share"
  recovery_window_in_days = 30

  create_policy       = true
  block_public_policy = true
  policy_statements = {
    read = {
      sid = "AllowAccountRead"
      principals = [{
        type        = "AWS"
        identifiers = ["arn:aws:iam::${local.env_account_id}:root"]
      }]
      actions   = ["secretsmanager:GetSecretValue"]
      resources = ["*"]
    }
  }

  ignore_secret_changes = true
  secret_string = jsonencode({
    fms_general_bucket   = ""
    fms_general_kms_id   = ""
    fms_ho_bucket        = ""
    fms_ho_kms_id        = ""
    fms_specials_bucket  = ""
    fms_specials_kms_id  = ""
    gems_general_bucket  = ""
    gems_general_kms_id  = ""
    mdss_general_bucket  = ""
    mdss_general_kms_id  = ""
    mdss_specials_bucket = ""
    mdss_specials_kms_id = ""
    mdss_ho_bucket       = ""
    mdss_ho_kms_id       = ""
    account_id           = ""
  })

  tags = local.tags
}

module "entra_app_details" {
  count  = local.is-test ? 0 : 1
  source = "terraform-aws-modules/secrets-manager/aws"

  name_prefix             = "entra_app_details"
  description             = "details for the entra app"
  recovery_window_in_days = 30

  create_policy       = true
  block_public_policy = true
  policy_statements = {
    read = {
      sid = "AllowAccountRead"
      principals = [{
        type        = "AWS"
        identifiers = ["arn:aws:iam::${local.env_account_id}:root"]
      }]
      actions   = ["secretsmanager:GetSecretValue"]
      resources = ["*"]
    }
  }

  ignore_secret_changes = true
  secret_string = jsonencode({
    tenant_id     = ""
    client_id     = ""
    client_secret = ""
  })

  tags = local.tags
}

data "aws_secretsmanager_secret_version" "entra_app_details" {
  count     = local.is-test ? 0 : 1
  secret_id = module.entra_app_details[0].secret_id
}

module "gov_notify_details" {
  count  = local.is-test ? 0 : 1
  source = "terraform-aws-modules/secrets-manager/aws"

  name_prefix             = "gov_notify_details"
  description             = "Keys for gov notify."
  recovery_window_in_days = 30

  create_policy       = true
  block_public_policy = true
  policy_statements = {
    read = {
      sid = "AllowAccountRead"
      principals = [{
        type        = "AWS"
        identifiers = ["arn:aws:iam::${local.env_account_id}:root"]
      }]
      actions   = ["secretsmanager:GetSecretValue"]
      resources = ["*"]
    }
  }

  ignore_secret_changes = true
  secret_string = jsonencode({
    api_key          = ""
    ear_sar_template = ""
    reply_key        = ""
    emails           = ""
  })

  tags = local.tags
}

data "aws_secretsmanager_secret_version" "gov_notify_details" {
  count     = local.is-test ? 0 : 1
  secret_id = module.gov_notify_details[0].secret_id
}

module "cpr_api_trigger" {
  source  = "terraform-aws-modules/secrets-manager/aws"
  version = "2.2.0"

  name        = "cpr/trigger-pipeline/key"
  description = "API key for CPR"

  create_secret_version = false

  create_policy       = true
  block_public_policy = true
  policy_statements = {
    lambda = {
      sid = "LambdaReadWrite"
      principals = [{
        type        = "AWS"
        identifiers = [module.trigger_cpr_job_iam_role.arn]
      }]
      actions = [
        "secretsmanager:DescribeSecret",
        "secretsmanager:GetSecretValue",
      ]
      resources = ["*"]
    }
    read = {
      sid = "AllowAccountRead"
      principals = [{
        type        = "AWS"
        identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
      }]
      actions   = ["secretsmanager:DescribeSecret"]
      resources = ["*"]
    }
  }


  tags = local.tags
}

module "send_data_quality_tables_to_serco_secret" {
  source  = "terraform-aws-modules/secrets-manager/aws"
  version = "2.2.0"

  name        = "send-dq-issues/gov-notify"
  description = "Gov notify details for em dq processes"

  create_policy       = true
  block_public_policy = true
  policy_statements = {
    read = {
      sid = "AllowAccountRead"
      principals = [{
        type        = "AWS"
        identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
      }]
      actions   = ["secretsmanager:DescribeSecret"]
      resources = ["*"]
    }
  }

  create_secret_version = false

  tags = local.tags
}

data "aws_secretsmanager_secret_version" "send_data_quality_tables_to_serco" {
  secret_id = module.send_data_quality_tables_to_serco_secret.secret_id
}
