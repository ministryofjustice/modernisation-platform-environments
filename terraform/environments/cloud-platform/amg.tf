#------------------------------------------------------------------------------
# Amazon Managed Grafana (AMG) — dashboard and alerting layer
#
# One AMG workspace per tier (cloud-platform#8560): cloud-platform-live serves
# the BUs' live AMP workspaces, cloud-platform-nonlive their non-live AMP
# workspaces, and cloud-platform-development is a test workspace for ephemeral
# clusters. Hosts are set by local.amg_host_workspaces. Each workspace queries
# AMP and CloudWatch as data sources; metric data stays in the source accounts
# and AMG is a query and visualisation layer only.
#
# BU users get the workspace Viewer role, plus View (live) or Edit (non-live)
# on their BU's folder. Metric separation between BUs is enforced by per-BU
# data-source Query permissions (grafana-objects.tf), per the security team's
# requirement for default-deny visibility across BUs.
#
# Authentication: IAM Identity Center (SSO) — aligned with ADR-004.
#------------------------------------------------------------------------------

#------------------------------------------------------------------------------
# AMG workspace IAM role — allows AMG to reach its data sources
#------------------------------------------------------------------------------

resource "aws_iam_role" "amg" {
  count = local.enable_amg ? 1 : 0

  name = "${terraform.workspace}-amg"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Principal = {
          Service = "grafana.amazonaws.com"
        }
        Action = "sts:AssumeRole"
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
        }
      }
    ]
  })

  tags = merge(local.tags, {
    component = "observability"
  })
}

#------------------------------------------------------------------------------
# AMG data source permissions — AMP read + CloudWatch read
#
# Both are granted unconditionally: each AMG workspace must be able to query
# whichever metrics backend a cluster runs (AMP for Option A, CloudWatch for
# Option D), and both remain in play until the ADR-005 decision gate.
#------------------------------------------------------------------------------

resource "aws_iam_role_policy" "amg_amp_read" {
  # checkov:skip=CKV_AWS_355:AMG must query multiple AMP workspaces, and aps:ListWorkspaces is not resource-scopable. Cross-account BU AMP access is scoped per BU via the amg-amp-query assume-roles (amg_bu_amp_assume, cloud-platform#8509).
  count = local.enable_amg ? 1 : 0

  name = "amp-query"
  role = aws_iam_role.amg[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "aps:QueryMetrics",
          "aps:GetSeries",
          "aps:GetLabels",
          "aps:GetMetricMetadata",
          "aps:ListWorkspaces",
          "aps:DescribeWorkspace"
        ]
        Resource = "*"
      }
    ]
  })
}

# Cross-account AMP query: assume each enabled BU's amg-amp-query role, which
# trusts this workspace role and is scoped to that BU's AMP workspace.
resource "aws_iam_role_policy" "amg_bu_amp_assume" {
  count = local.manage_grafana_objects ? 1 : 0

  name = "bu-amp-assume"
  role = aws_iam_role.amg[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = "sts:AssumeRole"
        Resource = [
          for bu in values(local.grafana_bus) :
          "arn:aws:iam::${local.environment_management.account_ids[bu.amp_workspace_alias]}:role/${local.bu_amp_query_role_name}"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy" "amg_cloudwatch_read" {
  # checkov:skip=CKV_AWS_355:AMG must query CloudWatch metrics/logs across BU accounts, and List/Describe actions here are not resource-scopable. Per-BU resource scoping via dedicated data-source assume-roles is tracked in cloud-platform#8509 (BU metric isolation).
  count = local.enable_amg ? 1 : 0

  name = "cloudwatch-query"
  role = aws_iam_role.amg[0].id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "cloudwatch:DescribeAlarmsForMetric",
          "cloudwatch:DescribeAlarmHistory",
          "cloudwatch:DescribeAlarms",
          "cloudwatch:ListMetrics",
          "cloudwatch:GetMetricData",
          "cloudwatch:GetInsightRuleReport",
          "logs:DescribeLogGroups",
          "logs:GetLogGroupFields",
          "logs:StartQuery",
          "logs:StopQuery",
          "logs:GetQueryResults",
          "logs:GetLogEvents",
          "ec2:DescribeTags",
          "ec2:DescribeInstances",
          "ec2:DescribeRegions",
          "tag:GetResources"
        ]
        Resource = "*"
      }
    ]
  })
}

#------------------------------------------------------------------------------
# AMG workspace
#------------------------------------------------------------------------------

resource "aws_grafana_workspace" "this" {
  count = local.enable_amg ? 1 : 0

  name                     = local.amg_workspace_name
  description              = "Centralised observability dashboards and alerting (${terraform.workspace})"
  account_access_type      = "CURRENT_ACCOUNT"
  authentication_providers = ["AWS_SSO"]
  permission_type          = "SERVICE_MANAGED"
  role_arn                 = aws_iam_role.amg[0].arn
  grafana_version          = "12.4"

  # Grafana-managed (unified) alerting must be enabled before AMG will accept an
  # upgrade to Grafana v12 (otherwise UpdateWorkspaceConfiguration returns
  # "Grafana alerting must be enabled before upgrading to v12").
  configuration = jsonencode({
    plugins = {
      pluginAdminEnabled = false
    }
    unifiedAlerting = {
      enabled = true
    }
  })

  data_sources = [
    "PROMETHEUS",
    "CLOUDWATCH",
  ]

  notification_destinations = ["SNS"]

  tags = merge(local.tags, {
    component = "observability"
  })
}

#------------------------------------------------------------------------------
# AMG workspace role association — platform engineers get ADMIN
#------------------------------------------------------------------------------

# IDC group IDs are hardcoded because the ModernisationPlatformSSOReadOnly role
# returns ResourceNotFoundException when calling GetGroupId despite having
# identitystore:Get*. This mirrors the same workaround (and the same two groups)
# used for ArgoCD RBAC in cluster/locals.tf.
# TODO: switch back to a data.aws_identitystore_group lookup once the read role
# permissions are fixed.
locals {
  cloud_platform_engineers_group_id = "664252b4-7021-701e-49b9-6c46ccc7899e"
  # AWS ProServe team building the platform; needs AMG access to inspect dashboards.
  container_platform_aws_group_id = "7682a204-00f1-7031-257e-713bb28289c6"
}

resource "aws_grafana_role_association" "platform_admin" {
  count = local.enable_amg ? 1 : 0

  role = "ADMIN"
  group_ids = [
    local.cloud_platform_engineers_group_id,
    local.container_platform_aws_group_id,
  ]
  workspace_id = aws_grafana_workspace.this[0].id
}

# Octo users need a workspace role before AMG permits SSO sign-in (live and
# non-live only). Their
# Grafana team membership and BU-scoped data permissions are managed separately
# in grafana-objects.tf.
resource "aws_grafana_role_association" "octo_nonlive_viewer" {
  count = local.enable_amg && contains(["cloud-platform-nonlive", "cloud-platform-live"], terraform.workspace) ? 1 : 0

  role         = "VIEWER"
  group_ids    = local.enable_amg && contains(["cloud-platform-nonlive", "cloud-platform-live"], terraform.workspace) ? [local.idc_group_id_by_name[local.business_units.octo.parent_group]] : []
  workspace_id = aws_grafana_workspace.this[0].id
}

#------------------------------------------------------------------------------
# AMG service account — used to manage Grafana-internal objects as code
#
# The Grafana Terraform provider (teams, data sources, data-source permissions,
# folders — see grafana-objects.tf in this component / cloud-platform#8509)
# authenticates to the workspace with a service account TOKEN. The account is
# managed here (Terraform); the token is short-lived (AMG max 30 days) and is
# minted per pipeline run, not stored. ADMIN role so it can manage teams,
# data sources and their permissions.
#------------------------------------------------------------------------------

resource "aws_grafana_workspace_service_account" "iac" {
  count = local.enable_amg ? 1 : 0

  name         = "iac-grafana-objects"
  grafana_role = "ADMIN"
  workspace_id = aws_grafana_workspace.this[0].id
}

#------------------------------------------------------------------------------
# Outputs
#------------------------------------------------------------------------------

output "amg_service_account_id" {
  description = "AMG service account id used by the grafana-objects pipeline to mint short-lived API tokens"
  value       = local.enable_amg ? aws_grafana_workspace_service_account.iac[0].service_account_id : null
}

output "amg_workspace_endpoint" {
  description = "AMG workspace URL for browser access"
  value       = local.enable_amg ? aws_grafana_workspace.this[0].endpoint : null
}

output "amg_workspace_id" {
  description = "AMG workspace ID"
  value       = local.enable_amg ? aws_grafana_workspace.this[0].id : null
}
