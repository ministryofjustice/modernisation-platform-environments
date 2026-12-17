locals {
  gc_loki_enabled = local.environment == "production"
  gc_loki_uid     = "cp3-logs"
  gc_loki_api     = "${trimsuffix(grafana_cloud_stack.observability_platform.url, "/")}/api"
  gc_loki_headers = sensitive({ Authorization = "Bearer ${grafana_cloud_stack_service_account_token.terraform.key}" })

  # Match the explicit CP cluster inventory, not an arbitrary cluster with a similar name.
  gc_loki_clusters = sort(distinct(flatten([
    for config in local.environment_configurations_gc : keys(config.tenant_configuration["cloud-platform"].aws_accounts)
  ])))

  # A missing is_alloy marker must never grant access. Do not infer grants from owner or app.
  gc_loki_team_rules = local.gc_loki_enabled ? {
    cloud-platform-engineers = [trimspace(<<-RULE
      {cluster=~"${join("|", local.gc_loki_clusters)}",namespace=~".+",namespace!="grafana-alloy",is_alloy="false"}
    RULE
    )]
    test-webops = ["{cluster=\"container-platform-octo-nonlive\",namespace=\"jake-hello-world-dev\",is_alloy=\"false\"}"]
    # Team rules also constrain Admins. OR this grant with any other memberships.
    (local.gc_platform_github_team) = ["{cluster=~\".+\"}"]
  } : {}
  gc_loki_readers = { for slug, team in grafana_team.loki : slug => team if slug != local.gc_platform_github_team }
}

# Keep these teams out of the AWS and GitHub data source grants.
resource "grafana_team" "loki" {
  for_each = local.gc_loki_team_rules
  provider = grafana.stack

  name = each.key
}

resource "grafana_team_external_group" "loki" {
  for_each = grafana_team.loki
  provider = grafana.stack

  team_id = each.value.id
  groups  = ["@ministryofjustice/${each.key}"]
}

resource "grafana_role_assignment_item" "loki_explorer" {
  for_each = local.gc_loki_readers
  provider = grafana.stack

  role_uid = data.grafana_role.platform-explorer[0].uid
  team_id  = each.value.id
}

# The provider can look up a single UID but cannot list the stack's Loki sources.
data "http" "gc_loki_inventory" {
  count = local.gc_loki_enabled ? 1 : 0

  url             = "${local.gc_loki_api}/datasources"
  request_headers = local.gc_loki_headers

  lifecycle {
    precondition {
      condition     = grafana_cloud_stack.observability_platform.id == "1907875" && local.gc_loki_api == "https://mojobservabilityproduction.grafana.net/api"
      error_message = "Only the OP production stack can manage CP log access."
    }
    postcondition {
      # GET /api/datasources is not paginated and defaults to a limit of 5000.
      condition = self.status_code == 200 && length(jsondecode(self.response_body)) < 5000 && anytrue([
        for source in jsondecode(self.response_body) : source.type == "loki" && source.readOnly && source.uid != local.gc_loki_uid
      ])
      error_message = "Cannot verify a complete inventory including the Cloud-provisioned Loki data source."
    }
  }
}

locals {
  gc_loki_admin_uids = local.gc_loki_enabled ? toset([
    for source in jsondecode(data.http.gc_loki_inventory[0].response_body) : source.uid
    if source.type == "loki" && source.uid != local.gc_loki_uid
  ]) : toset([])
}

# Empty authoritative grants remove Viewer, Editor, direct and team permissions. Admin retains access.
resource "grafana_data_source_permission" "loki_admin" {
  for_each = local.gc_loki_admin_uids
  provider = grafana.stack

  datasource_uid  = each.key
  datasource_type = "loki"
}

# Cloud access policy selectors override team LBAC, so the dedicated reader must have none.
resource "grafana_cloud_access_policy" "loki_read" {
  count    = local.gc_loki_enabled ? 1 : 0
  provider = grafana.cloud

  name   = "${grafana_cloud_stack.observability_platform.slug}-cp3-logs-read"
  region = grafana_cloud_stack.observability_platform.region_slug
  scopes = ["logs:read"]

  realm {
    type       = "stack"
    identifier = grafana_cloud_stack.observability_platform.id
  }
}

# Create an editable source without credentials until grants and rules have been verified.
resource "grafana_data_source" "loki" {
  count    = local.gc_loki_enabled ? 1 : 0
  provider = grafana.stack

  uid                 = local.gc_loki_uid
  name                = local.gc_loki_uid
  type                = "loki"
  url                 = grafana_cloud_stack.observability_platform.logs_url
  basic_auth_enabled  = true
  basic_auth_username = tostring(grafana_cloud_stack.observability_platform.logs_user_id)

  depends_on = [grafana_data_source_permission.loki_admin]
}

resource "grafana_data_source_config_lbac_rules" "loki" {
  count    = local.gc_loki_enabled ? 1 : 0
  provider = grafana.stack

  datasource_uid = grafana_data_source.loki[0].uid
  rules = jsonencode({
    for slug, team in grafana_team.loki : team.team_uid => local.gc_loki_team_rules[slug]
  })

  lifecycle {
    precondition {
      condition     = length(local.gc_loki_clusters) > 0 && alltrue([for cluster in local.gc_loki_clusters : can(regex("^(cloud|container)-platform-[a-z0-9-]+$", cluster))])
      error_message = "Only literal Cloud Platform and Container Platform cluster names can enter the Loki selector."
    }
  }
}

# Query without a matching team rule would give access to every stream. Check what
# Grafana actually stored before granting either team Query.
data "http" "gc_loki_rules" {
  count = local.gc_loki_enabled ? 1 : 0

  url             = "${local.gc_loki_api}/datasources/uid/${local.gc_loki_uid}/lbac/teams"
  request_headers = local.gc_loki_headers
  depends_on      = [grafana_data_source_config_lbac_rules.loki]

  lifecycle {
    postcondition {
      condition = self.status_code == 200 && jsonencode({
        # Grafana's LBAC API documents both spellings of the team UID.
        for rule in jsondecode(self.response_body).rules : try(rule.teamUid, rule.teamUId) => rule.rules
      }) == grafana_data_source_config_lbac_rules.loki[0].rules
      error_message = "Grafana did not return the expected team LBAC rules. Do not grant Query."
    }
  }
}

resource "grafana_data_source_permission" "loki_query" {
  count    = local.gc_loki_enabled ? 1 : 0
  provider = grafana.stack

  datasource_uid  = grafana_data_source_config_lbac_rules.loki[0].datasource_uid
  datasource_type = "loki"
  dynamic "permissions" {
    for_each = local.gc_loki_readers
    content {
      team_id    = permissions.value.id
      permission = "Query"
    }
  }

  depends_on = [data.http.gc_loki_rules]
}

# The permission resource ignores fixed and inherited grants. Refuse to sign off an
# inventory with any other readers, including a wildcard role on the Cloud source.
data "http" "gc_loki_access" {
  for_each = local.gc_loki_enabled ? setunion(local.gc_loki_admin_uids, toset([local.gc_loki_uid])) : toset([])

  url             = "${local.gc_loki_api}/access-control/datasources/${urlencode(each.key)}?ds_type=loki"
  request_headers = local.gc_loki_headers
  depends_on      = [grafana_data_source_permission.loki_admin, grafana_data_source_permission.loki_query]

  lifecycle {
    postcondition {
      condition = self.status_code == 200 && sort([
        for grant in jsondecode(self.response_body) :
        try(grant.isManaged && !grant.isInherited && grant.permission == "Query" ? tostring(grant.teamId) : "unexpected", "unexpected")
        if try(grant.builtInRole, "") != "Admin"
      ]) == sort([for team in local.gc_loki_readers : tostring(team.team_id) if each.key == local.gc_loki_uid])
      error_message = "Unexpected Loki access on ${each.key}. Resolve inherited or custom roles before enabling collection."
    }
  }
}
