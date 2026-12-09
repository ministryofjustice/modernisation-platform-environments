locals {
  bu_accounts = jsondecode(
    file("${path.module}/accounts.json")
  ).accounts

  bu_all_accounts = {
    for account in local.bu_accounts :
    account => {
      workspace  = account
      account_id = local.environment_management.account_ids[account]
    }
  }

  bu_live_accounts = {
    for account in local.bu_accounts :
    trimsuffix(
      replace(account, "container-platform-", ""),
      "-live"
      ) => {
      workspace  = account
      account_id = local.environment_management.account_ids[account]
    }
    if endswith(account, "-live")
  }

  state_bucket_enabled = contains(
    [for account in values(local.bu_live_accounts) : account.workspace],
    terraform.workspace
  )

  current_business_unit = local.state_bucket_enabled ? upper(one([
    for bu, account in local.bu_live_accounts :
    bu
    if account.workspace == terraform.workspace
    ])) : upper(trimsuffix(
    replace(terraform.workspace, "container-platform-", ""),
    "-nonlive"
  ))

  current_bu_live_account = try(one([
    for bu, account in local.bu_live_accounts :
    account.workspace
    if upper(bu) == local.current_business_unit
  ]), null)

  current_bu_live_account_id = try(local.bu_live_accounts[lower(local.current_business_unit)].account_id, null)

  # Same-BU live and nonlive CP3 user Terraform OIDC roles that need the state bucket and KMS key.
  # Matched by ARN condition rather than principal so the policies don't fail if a role doesn't exist yet.
  state_access_accounts = {
    for account in local.bu_accounts :
    account => local.environment_management.account_ids[account]
    if upper(trimsuffix(trimsuffix(replace(account, "container-platform-", ""), "-live"), "-nonlive")) == local.current_business_unit
  }

  state_access_role_arns = flatten([
    for account_id in values(local.state_access_accounts) : [
      "arn:aws:iam::${account_id}:role/github-actions-cp3-user-terraform-plan",
      "arn:aws:iam::${account_id}:role/github-actions-cp3-user-terraform-apply"
    ]
  ])

  state_access_account_roots = [
    for account_id in values(local.state_access_accounts) : "arn:aws:iam::${account_id}:root"
  ]
}

module "state_bucket" {
  count  = local.state_bucket_enabled ? 1 : 0
  source = "github.com/ministryofjustice/modernisation-platform-terraform-s3-bucket?ref=66bd5c6aa0d0396442f0d4a63642029ff38d2a8a"

  providers = {
    aws.bucket-replication = aws
  }

  # Keep the prefix within the S3 module's 37-character limit.
  bucket_name        = "${terraform.workspace}-tf-state"
  ownership_controls = "BucketOwnerEnforced"

  replication_enabled = false
  versioning_enabled  = true

  sse_algorithm               = "aws:kms"
  custom_kms_key              = aws_kms_key.state[0].arn
  enforce_kms_request_headers = false

  bucket_policy_v2 = [
    {
      effect  = "Allow"
      actions = ["s3:GetObject", "s3:PutObject", "s3:DeleteObject", "s3:ListBucket"]
      principals = {
        type        = "AWS"
        identifiers = local.state_access_account_roots
      }
      conditions = [
        {
          test     = "ArnEquals"
          variable = "aws:PrincipalArn"
          values   = local.state_access_role_arns
        }
      ]
    }
  ]

  lifecycle_rule = [
    {
      id      = "disable-lifecycle"
      enabled = "Disabled"
    }
  ]

  tags = merge(local.tags, {
    business-unit = local.current_business_unit
    Purpose       = "Terraform state"
  })
}

resource "aws_kms_key" "state" {
  count = local.state_bucket_enabled ? 1 : 0

  description             = "KMS key for Terraform state bucket"
  enable_key_rotation     = true
  deletion_window_in_days = 30
  policy                  = data.aws_iam_policy_document.state_kms[0].json

  tags = merge(local.tags, {
    business-unit = local.current_business_unit
    Purpose       = "Terraform state"
  })
}

data "aws_iam_policy_document" "state_kms" {
  count = local.state_bucket_enabled ? 1 : 0

  statement {
    sid       = "EnableIAMPolicies"
    effect    = "Allow"
    actions   = ["kms:*"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"]
    }
  }

  statement {
    sid       = "AllowStateAccessFromBusinessUnitRoles"
    effect    = "Allow"
    actions   = ["kms:Decrypt", "kms:Encrypt", "kms:GenerateDataKey", "kms:DescribeKey"]
    resources = ["*"]
    principals {
      type        = "AWS"
      identifiers = local.state_access_account_roots
    }
    condition {
      test     = "ArnEquals"
      variable = "aws:PrincipalArn"
      values   = local.state_access_role_arns
    }
  }
}
