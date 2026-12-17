# GitHub SSO for the Grafana Cloud stack. Access is driven by membership of GitHub teams in the
# ministryofjustice organisation. The GitHub OAuth app is created manually (callback
# https://<stack>.grafana.net/login/github, scope read:org, approved by the organisation) and its
# credentials are stored in Secrets Manager.

locals {
  gc_platform_github_team = "observability-platform"
  gc_scoped_github_teams  = setunion(local.gc_platform_query_teams, toset(keys(local.gc_loki_readers)))

  gc_github_team_slugs = toset(concat(
    [local.gc_platform_github_team],
    [for tenant in values(local.gc_tenants) : tenant.github_team if tenant.github_team != null],
    tolist(local.gc_scoped_github_teams),
  ))

  # Use no basic role for explicitly scoped teams: Viewer can query default Cloud data sources.
  gc_github_role_attribute_path = join(" || ", concat(
    ["contains(groups[*], '@ministryofjustice/${local.gc_platform_github_team}') && 'Admin'"],
    [for slug in local.gc_scoped_github_teams : "contains(groups[*], '@ministryofjustice/${slug}') && 'None'"],
    ["'Viewer'"],
  ))
}

# GitHub team slug => numeric team ID, for the sign-in gate
data "github_team" "gc" {
  for_each = local.gc_github_team_slugs

  slug = each.key
}

resource "grafana_sso_settings" "github" {
  provider = grafana.stack

  provider_name = "github"

  oauth2_settings {
    name                  = "GitHub"
    client_id             = data.aws_secretsmanager_secret_version.grafana_cloud_github_oauth_client_id.secret_string
    client_secret         = data.aws_secretsmanager_secret_version.grafana_cloud_github_oauth_client_secret.secret_string
    allowed_organizations = "ministryofjustice"
    # read:org is needed to see org and team membership for the login gate and role mapping
    scopes        = "user:email,read:org"
    auto_login    = false
    allow_sign_up = true
    # GitHub teams are exposed to the mapping as groups in the form @org/team-slug
    role_attribute_path        = local.gc_github_role_attribute_path
    role_attribute_strict      = length(local.gc_scoped_github_teams) > 0
    skip_org_role_sync         = false
    allow_assign_grafana_admin = false
    # Only members of an allowed GitHub team can sign in
    team_ids = join(",", [for team in data.github_team.gc : team.id])
  }
}

# One Grafana team and folder per Grafana Cloud tenant that has a GitHub team. The tenant's AWS
# data sources, and those shared with it, grant Query to the team (grafana-cloud-data-sources.tf).
module "grafana_cloud_team" {
  for_each = {
    for name, tenant in local.gc_tenants : name => tenant if tenant.github_team != null
  }
  source = "./modules/grafana-cloud/team"

  providers = {
    grafana = grafana.stack
  }

  name        = each.key
  github_team = each.value.github_team
}

# Query access for the Modernisation Platform and Cloud Platform GitHub teams
locals {
  gc_platform_query_teams = toset([
    "modernisation-platform",
    "cloud-platform",
  ])
}

module "grafana_cloud_account_ownership" {
  source = "./modules/grafana-cloud/account-ownership"

  enabled                              = length(local.gc_platform_query_teams) > 0
  accounts                             = toset(keys(local.gc_accounts))
  modernisation_platform_account_names = nonsensitive(toset(keys(local.environment_management.account_ids)))
  nonmp_account_names                  = nonsensitive(toset(keys(local.nonmp_account_ids)))
}

resource "grafana_team" "platform-query" {
  for_each = local.gc_platform_query_teams
  provider = grafana.stack

  name = each.key
}

resource "grafana_team_external_group" "platform-query" {
  for_each = grafana_team.platform-query
  provider = grafana.stack

  team_id = each.value.id
  groups  = ["@ministryofjustice/${each.key}"]
}

# Explorer opens Explore/Drilldown but does not grant query access to any data source.
data "grafana_role" "platform-explorer" {
  count    = length(local.gc_scoped_github_teams) > 0 ? 1 : 0
  provider = grafana.stack

  name = "fixed:datasources:explorer"
}

resource "grafana_role_assignment_item" "platform-explorer" {
  for_each = grafana_team.platform-query
  provider = grafana.stack

  role_uid = data.grafana_role.platform-explorer[0].uid
  team_id  = each.value.id
}
