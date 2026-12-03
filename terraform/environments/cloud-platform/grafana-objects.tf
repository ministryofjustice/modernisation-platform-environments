#------------------------------------------------------------------------------
# BU metric isolation (cloud-platform#8509)
#
# For each BU: a Grafana Team (membership synced from its IAM Identity Center
# group), a Prometheus data source pointing at that BU's AMP workspace, a
# data-source permission granting ONLY that team Query access, and a per-BU
# folder the team can view.
#
# Default-deny: grafana_data_source_permission manages the ENTIRE permission set
# for a data source. Granting Query to only the BU's team — and deliberately NOT
# granting the built-in Viewer/Editor basic roles — removes default query access
# for everyone else, including other BUs' users, in dashboards and in Explore.
# Folder permissions alone would not achieve this; they gate dashboard
# visibility, not querying.
#
# All resources are keyed on local.grafana_bus, which is empty unless the
# workspace hosts AMG and has at least one BU with grafana_enabled for its tier.
#------------------------------------------------------------------------------

locals {
  # Per-workspace BU definitions, following the same per-workspace map idiom as
  # local.environment_configurations. Each entry maps a BU to its AMP workspace
  # alias and the identity groups (by NAME) whose members form its Grafana team.
  #
  # idc_group_names is a LIST because a BU has many delivery teams: every group
  # granted access to any namespace in the BU should get Grafana access to that
  # BU's metrics. In future this list is expected to be derived from the
  # access[].group entries across that BU's product.yaml files in
  # container-platform-environments (deduplicated per BU). Isolation granularity
  # is the BU, which matches the requirement.
  #
  # Group names (not IDs) are used here; they are resolved to IdC group IDs by
  # data.aws_identitystore_groups below. product.yaml carries names, and AMG
  # team sync needs IDs, so resolving here avoids hardcoding IDs.
  #
  # Shared BU -> parent IdC group mapping, sourced from the single
  # business-units.json consumed by this component, cluster/ and cluster-core/
  # (cloud-platform#8558). Real production BUs ONLY — simulated BUs for the
  # #8509 ephemeral-cluster PoC are kept out of this file (see
  # grafana_simulated_bus_dev below) so the ArgoCD components, which read the
  # same file, never see them.
  business_units = jsondecode(file("${path.module}/business-units.json")).business_units

  # Real-BU Grafana maps per tier, derived from the shared file. Each AMG
  # workspace carries only its own tier's AMP workspaces (cloud-platform#8560),
  # so there is one data source per BU per workspace. idc_group_names stays a
  # LIST (a BU has many delivery teams); here it holds the BU's single parent
  # group.
  #
  # A BU is only included for a tier once its grafana_enabled.<tier> flag in
  # business-units.json is true, i.e. its AMP workspace exists (#8517). Missing
  # flags default to false, so a new BU cannot break the plan for existing BUs.
  grafana_bus_real = {
    for tier in ["live", "nonlive"] : tier => {
      for k, bu in local.business_units : k => {
        amp_workspace_alias = bu.amp_workspace_aliases[tier]
        idc_group_names     = [bu.parent_group]
      } if try(bu.grafana_enabled[tier], false)
    }
  }

  # Dev-only simulated BUs for the #8509 ephemeral-cluster isolation PoC. Merged
  # into bus_by_workspace ONLY on cloud-platform-development, and NEVER read by
  # the ArgoCD components (they consume business-units.json, which this map is
  # deliberately not part of). To run the PoC, paste the ephemeral cluster's AMP
  # workspace alias and the real IdC group names here, e.g.:
  #   "bu1" = { amp_workspace_alias = "cp-DDMM-HHMM-bu1-metrics", idc_group_names = ["cloud-platform-engineers"] }
  # Left empty on commit so no stale alias can fail a plan.
  grafana_simulated_bus_dev = {}

  # Per-workspace BU map. Live and non-live each carry the real BUs for their
  # own tier only (gated per BU by grafana_enabled, see above); development
  # carries only the dev simulated BUs.
  bus_by_workspace = {
    "cloud-platform-live"        = local.grafana_bus_real["live"]
    "cloud-platform-nonlive"     = local.grafana_bus_real["nonlive"]
    "cloud-platform-development" = local.grafana_simulated_bus_dev
  }

  # The Grafana provider authenticates with a token minted from the
  # iac-grafana-objects service account (amg.tf). On the first apply of a fresh
  # AMG host workspace that service account does not exist yet, so the provider
  # is unauthenticated and creating any grafana_* resource in that same apply
  # fails. Objects are only planned once a BU is enabled, so enable the first BU
  # in a later apply than the one that creates the workspace and service account.
  grafana_bus            = local.enable_amg ? lookup(local.bus_by_workspace, terraform.workspace, {}) : {}
  manage_grafana_objects = length(local.grafana_bus) > 0
  load_idc_group_ids     = local.manage_grafana_objects || (local.enable_amg && terraform.workspace == "cloud-platform-nonlive")

  # Name of the per-BU query role created in each BU account by cluster-components.
  bu_amp_query_role_name = "amg-amp-query"

  bu_permission = terraform.workspace == "cloud-platform-nonlive" ? "Edit" : "View"

  # Map of IdC group display name -> group ID, resolved via the read-only
  # Identity Center provider. Uses the plural aws_identitystore_groups data
  # source (ListGroups API); the singular data source's GetGroupId /
  # alternate_identifier path is denied for this role, and its filter{} block
  # was removed in AWS provider v6. Verified via spike (cloud-platform#8509).
  idc_group_id_by_name = local.load_idc_group_ids ? {
    for g in data.aws_identitystore_groups.all[0].groups : g.display_name => g.group_id
  } : {}
}

#------------------------------------------------------------------------------
# Resolve IdC group names -> IDs (only where AMG exists)
#------------------------------------------------------------------------------

data "aws_ssoadmin_instances" "this" {
  count    = local.load_idc_group_ids ? 1 : 0
  provider = aws.sso-readonly
}

data "aws_identitystore_groups" "all" {
  count    = local.load_idc_group_ids ? 1 : 0
  provider = aws.sso-readonly

  identity_store_id = tolist(data.aws_ssoadmin_instances.this[0].identity_store_ids)[0]
}

#------------------------------------------------------------------------------
# Per-BU AMP workspace ID
#
# The AMP workspace lives in the BU's own account, which the hub cannot list, so
# the ID is read from an SSM parameter published by the BU's cluster-components
# in core-shared-services-production (via the shared-configuration-access role).
# cluster-components must therefore be applied on the BU's workspace before its
# grafana_enabled flag is set.
#------------------------------------------------------------------------------

data "aws_ssm_parameter" "bu_amp_workspace_id" {
  for_each = local.grafana_bus
  provider = aws.shared-configuration-access

  name = "/${lower(local.vpc_name)}/cloud-platform/amp/${each.value.amp_workspace_alias}/workspace-id"
}

#------------------------------------------------------------------------------
# Teams — one Grafana team per BU, membership synced from that BU's identity
# groups (many groups per BU: every delivery team with access to the BU)
#------------------------------------------------------------------------------

resource "grafana_team" "bu" {
  for_each = local.grafana_bus

  name = "bu-${each.key}"
}

resource "grafana_team_external_group" "bu" {
  for_each = local.grafana_bus

  team_id = grafana_team.bu[each.key].id
  # Many identity groups map into one BU team — every team with access to the BU
  # gets that BU's metrics. Resolve each group name to its IdC group ID (AMG
  # team sync matches on ID). distinct() because the same group can appear more
  # than once when derived from product.yaml (one entry per role/cluster).
  groups = distinct([
    for name in each.value.idc_group_names : local.idc_group_id_by_name[name]
  ])
}

#------------------------------------------------------------------------------
# Workspace login — IdC groups must hold a workspace role to sign in at all
#
# Team sync does not grant login. Every BU group gets the Viewer role; what
# they can then see, query or edit is set by the data-source and folder
# permissions below, which grant nothing to the built-in basic roles. Dashboard
# authoring on non-live comes from the folder Edit permission (bu_permission),
# so the workspace Editor role is not needed.
#------------------------------------------------------------------------------

resource "aws_grafana_role_association" "bu" {
  count = local.manage_grafana_objects ? 1 : 0

  role = "VIEWER"
  group_ids = distinct(flatten([
    for bu in values(local.grafana_bus) : [
      for name in bu.idc_group_names : local.idc_group_id_by_name[name]
    ]
  ]))
  workspace_id = aws_grafana_workspace.this[0].id
}

#------------------------------------------------------------------------------
# Per-BU AMP data source
#
# AMG v12+ uses the dedicated Amazon Managed Service for Prometheus plugin;
# SigV4 is built in. The AMP workspace lives in the BU's own account, so the AMG
# workspace role assumes that account's amg-amp-query role (created by
# cluster-components) to query it.
#------------------------------------------------------------------------------

resource "grafana_data_source" "bu_amp" {
  for_each = local.grafana_bus

  type = "grafana-amazonprometheus-datasource"
  name = "amp-${each.key}"
  url  = "https://aps-workspaces.${data.aws_region.current.region}.amazonaws.com/workspaces/${data.aws_ssm_parameter.bu_amp_workspace_id[each.key].value}"

  json_data_encoded = jsonencode({
    httpMethod    = "POST"
    sigV4Auth     = true
    sigV4AuthType = "ec2_iam_role"
    sigV4Region   = data.aws_region.current.region

    sigV4AssumeRoleArn = "arn:aws:iam::${local.environment_management.account_ids[each.value.amp_workspace_alias]}:role/${local.bu_amp_query_role_name}"
  })
}

#------------------------------------------------------------------------------
# Data-source permissions — the isolation control
#------------------------------------------------------------------------------

resource "grafana_data_source_permission" "bu_amp" {
  for_each = local.grafana_bus

  datasource_uid = grafana_data_source.bu_amp[each.key].uid

  # Only this BU's team may query. No built-in role is granted, so Viewer and
  # Editor (i.e. every other BU's users) are denied by default.
  permissions {
    team_id    = grafana_team.bu[each.key].id
    permission = "Query"
  }
}

#------------------------------------------------------------------------------
# Per-BU folders — dashboard visibility scoped to the team
#------------------------------------------------------------------------------

resource "grafana_folder" "bu" {
  for_each = local.grafana_bus

  title = "BU ${each.key}"
}

resource "grafana_folder_permission" "bu" {
  for_each = local.grafana_bus

  folder_uid = grafana_folder.bu[each.key].uid

  permissions {
    team_id    = grafana_team.bu[each.key].id
    permission = local.bu_permission
  }
}

#------------------------------------------------------------------------------
# Per-BU dashboard — one minimal dashboard in each BU folder
#
# Exists to make the isolation acceptance test exercisable end to end
# (cloud-platform#8509): the test is "a BU-A viewer cannot see or query BU-B
# metrics in a dashboard or in Explore", and that needs a dashboard to look at.
#
# Each dashboard lives in its own BU folder and queries ONLY that BU's data
# source (grafana_data_source.bu_amp[each.key]). Because the data-source
# permission grants Query to that BU's team alone, a user from another BU
# opening this dashboard sees the panel but the query is denied — the same
# default-deny control validated in Explore, surfaced in a dashboard.
#
# Deliberately minimal: a single panel on `up`, which every AMP scrape target
# emits, so the panel also doubles as a "are metrics reaching this BU's AMP
# workspace?" signal. Rich dashboards-as-code is tracked separately (#8510).
#------------------------------------------------------------------------------

resource "grafana_dashboard" "bu" {
  for_each = local.grafana_bus

  folder = grafana_folder.bu[each.key].uid

  config_json = jsonencode({
    title         = "BU ${each.key} — metrics"
    uid           = "bu-${each.key}-metrics"
    schemaVersion = 39
    time          = { from = "now-6h", to = "now" }
    panels = [
      {
        id      = 1
        type    = "timeseries"
        title   = "Scrape target up (${each.key})"
        gridPos = { h = 8, w = 24, x = 0, y = 0 }
        datasource = {
          type = "grafana-amazonprometheus-datasource"
          uid  = grafana_data_source.bu_amp[each.key].uid
        }
        targets = [
          {
            refId = "A"
            expr  = "up"
            datasource = {
              type = "grafana-amazonprometheus-datasource"
              uid  = grafana_data_source.bu_amp[each.key].uid
            }
          }
        ]
      }
    ]
  })
}
