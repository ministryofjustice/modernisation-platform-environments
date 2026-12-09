# Passwordless Redshift user for dbt. Credentials are issued at runtime via
# redshift:GetClusterCredentials (IAM auth). No static password is stored.

locals {
  read_grants = {
    for schema in var.source_schemas :
    schema => schema
  }
}

resource "aws_secretsmanager_secret" "this" {
  #checkov:skip=CKV2_AWS_57: "Ignore - no password to rotate; user is passwordless (IAM auth)"
  #checkov:skip=CKV_AWS_149: "Using KMS encryption via kms_key_id"
  description = "Redshift connect details for ${var.username} (IAM auth, no password)"
  name        = "${var.project_id}-redshift-${var.user_key}-dbt-secret-${var.env}"
  kms_key_id  = var.kms_key_arn

  tags = merge(
    var.tags,
    {
      dpr-name          = "${var.project_id}-redshift-${var.user_key}-dbt-secret-${var.env}"
      dpr-resource-type = "Secret"
      dpr-jira          = var.jira
    }
  )
}

resource "aws_secretsmanager_secret_version" "this" {
  secret_id = aws_secretsmanager_secret.this.id
  secret_string = jsonencode({
    username            = var.username
    auth                = "iam"
    engine              = "redshift"
    host                = var.cluster_endpoint
    port                = tostring(var.cluster_port)
    dbClusterIdentifier = var.cluster_identifier
    database            = var.database_name
  })
}

resource "aws_redshiftdata_statement" "create_user" {
  cluster_identifier = var.cluster_identifier
  database           = var.database_name
  db_user            = var.admin_db_user
  statement_name     = "create-${var.user_key}-dbt-user-${var.env}"
  sql                = "CALL create_user_if_missing('${var.username}');"
}

resource "aws_redshiftdata_statement" "grant_create_on_database" {
  count = var.grant_create_on_database ? 1 : 0

  cluster_identifier = var.cluster_identifier
  database           = var.database_name
  db_user            = var.admin_db_user
  statement_name     = "grant-${var.user_key}-dbt-create-${var.env}"
  sql                = "GRANT CREATE ON DATABASE ${var.database_name} TO ${var.username};"

  depends_on = [aws_redshiftdata_statement.create_user]
}

resource "aws_redshiftdata_statement" "grant_schema_usage" {
  for_each = local.read_grants

  cluster_identifier = var.cluster_identifier
  database           = var.database_name
  db_user            = var.admin_db_user
  statement_name     = "grant-${var.user_key}-dbt-usage-${each.key}-${var.env}"
  sql                = "GRANT USAGE ON SCHEMA ${each.value} TO ${var.username};"

  depends_on = [aws_redshiftdata_statement.create_user]
}

resource "aws_redshiftdata_statement" "grant_schema_select" {
  for_each = local.read_grants

  cluster_identifier = var.cluster_identifier
  database           = var.database_name
  db_user            = var.admin_db_user
  statement_name     = "grant-${var.user_key}-dbt-select-${each.key}-${var.env}"
  sql                = "GRANT SELECT ON ALL TABLES IN SCHEMA ${each.value} TO ${var.username};"

  depends_on = [aws_redshiftdata_statement.grant_schema_usage]
}

# ---------------------------------------------------------------------------
# Per-user GitHub OIDC role. Policy is scoped to this username only, so adding
# a domain user later gets its own role without widening the generic one.
# ---------------------------------------------------------------------------

data "aws_iam_policy_document" "github_assume_role" {
  # checkov:skip=CKV_AWS_358: "Ensure AWS GitHub Actions OIDC authorization policies only allow safe claims and claim order"
  count = var.create_github_role ? 1 : 0

  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = ["arn:aws:iam::${var.account_id}:oidc-provider/token.actions.githubusercontent.com"]
    }

    condition {
      test     = "StringEquals"
      values   = ["sts.amazonaws.com"]
      variable = "token.actions.githubusercontent.com:aud"
    }

    condition {
      test     = "StringLike"
      values   = var.github_oidc_subs
      variable = "token.actions.githubusercontent.com:sub"
    }
  }
}

data "aws_iam_policy_document" "github_permissions" {
  count = var.create_github_role ? 1 : 0

  statement {
    sid       = "DescribeDatamartCluster"
    effect    = "Allow"
    actions   = ["redshift:DescribeClusters"]
    resources = [var.cluster_arn]
  }

  statement {
    sid     = "GetDbtUserCredentials"
    effect  = "Allow"
    actions = ["redshift:GetClusterCredentials"]
    resources = [
      "arn:aws:redshift:${var.account_region}:${var.account_id}:dbuser:${var.cluster_identifier}/${var.username}",
      "arn:aws:redshift:${var.account_region}:${var.account_id}:dbname:${var.cluster_identifier}/${var.database_name}",
    ]
  }
}

resource "aws_iam_policy" "github" {
  count = var.create_github_role ? 1 : 0

  name        = "${var.project_id}-dbt-${var.user_key}-github-deploy-policy"
  description = "Lets GitHub Actions get temporary Redshift credentials for ${var.username}"
  policy      = data.aws_iam_policy_document.github_permissions[0].json
  tags = merge(var.tags, {
    dpr-jira = var.jira
  })
}

resource "aws_iam_role" "github" {
  count = var.create_github_role ? 1 : 0

  name               = "${var.project_id}-dbt-${var.user_key}-github-deploy-role"
  assume_role_policy = data.aws_iam_policy_document.github_assume_role[0].json
  tags = merge(var.tags, {
    dpr-jira = var.jira
  })
}

resource "aws_iam_role_policy_attachment" "github" {
  count = var.create_github_role ? 1 : 0

  policy_arn = aws_iam_policy.github[0].arn
  role       = aws_iam_role.github[0].name
}
