# Role for hmpps-datahub-data-products dbt runs (self-hosted runner -> Redshift, IAM auth).
# Trust is scoped to this repo only, by its immutable owner and repo IDs.
# Temporary single-user setup: replace with one role per domain later.

data "aws_iam_policy_document" "dbt_datahub_github_assume_role_policy" {
  # checkov:skip=CKV_AWS_358: "Ensure AWS GitHub Actions OIDC authorization policies only allow safe claims and claim order"
  statement {
    effect  = "Allow"
    actions = ["sts:AssumeRoleWithWebIdentity"]

    principals {
      type        = "Federated"
      identifiers = ["arn:aws:iam::${data.aws_caller_identity.current.account_id}:oidc-provider/token.actions.githubusercontent.com"]
    }

    condition {
      test     = "StringEquals"
      values   = ["sts.amazonaws.com"]
      variable = "token.actions.githubusercontent.com:aud"
    }

    condition {
      test     = "StringLike"
      values   = ["repo:ministryofjustice@2203574/hmpps-datahub-data-products@1456835901:*"]
      variable = "token.actions.githubusercontent.com:sub"
    }
  }
}

data "aws_iam_policy_document" "dbt_datahub_github_policy" {
  # Look up the cluster endpoint in the workflow.
  statement {
    sid       = "DescribeDatamartCluster"
    effect    = "Allow"
    actions   = ["redshift:DescribeClusters"]
    resources = [module.datamart.cluster_arn]
  }

  # Temporary IAM credentials for the passwordless dbt user, on the datamart database only.
  statement {
    sid     = "GetDbtUserCredentials"
    effect  = "Allow"
    actions = ["redshift:GetClusterCredentials"]
    resources = [
      "arn:aws:redshift:${local.account_region}:${local.account_id}:dbuser:${module.datamart.cluster_identifier}/dbt_datahub",
      "arn:aws:redshift:${local.account_region}:${local.account_id}:dbname:${module.datamart.cluster_identifier}/datamart",
    ]
  }
}

resource "aws_iam_policy" "dbt_datahub_github_policy" {
  name        = "${local.project}-dbt-datahub-github-deploy-policy"
  description = "Lets hmpps-datahub-data-products dbt runs get temporary credentials for the dbt_datahub Redshift user"
  policy      = data.aws_iam_policy_document.dbt_datahub_github_policy.json
  tags        = local.tags
}

resource "aws_iam_role" "dbt_datahub_github_role" {
  name               = "${local.project}-dbt-datahub-github-deploy-role"
  assume_role_policy = data.aws_iam_policy_document.dbt_datahub_github_assume_role_policy.json
  tags               = local.tags
}

resource "aws_iam_role_policy_attachment" "dbt_datahub_github_policy" {
  policy_arn = aws_iam_policy.dbt_datahub_github_policy.arn
  role       = aws_iam_role.dbt_datahub_github_role.name
}
