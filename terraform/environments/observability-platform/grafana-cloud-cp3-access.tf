locals {
  gc_cp3_enabled    = local.environment == "production"
  gc_cp3_api        = "${trimsuffix(grafana_cloud_stack.observability_platform.url, "/")}/api"
  gc_cp3_headers    = sensitive({ Authorization = "Bearer ${grafana_cloud_stack_service_account_token.terraform.key}" })
  gc_cp3_ml_uid     = "grafanacloud-ml-metrics"
  gc_cp3_mimir_user = tostring(grafana_cloud_stack.observability_platform.prometheus_user_id)

  # Match the explicit CP inventory, not an arbitrary cluster with a similar name.
  gc_cp3_clusters = sort(distinct(flatten([
    for config in local.environment_configurations_gc : keys(config.tenant_configuration["cloud-platform"].aws_accounts)
  ])))
  gc_cp3_engineering = "cluster=~\"${join("|", local.gc_cp3_clusters)}\""
  gc_cp3_application = "cluster=\"container-platform-octo-nonlive\",namespace=\"jake-hello-world-dev\""

  # Alloy stamps is_alloy on every log line and metric. Series without it, such
  # as data written before the marker, are visible to OP only. Engineers also
  # see namespace-less node, kubelet, API server and cluster-scoped data.
  gc_cp3_engineering_rule = "{ ${local.gc_cp3_engineering},namespace!=\"grafana-alloy\",is_alloy=\"false\" }"
  gc_cp3_application_rule = "{ ${local.gc_cp3_application},is_alloy=\"false\" }"

  # Traces rules match resource attributes, with at most two conditions and no
  # negation (TraceQL negation also excludes spans without the attribute).
  # Alloy marks every span from grafana-alloy is_alloy="true", so for Alloy's
  # traces these match the rules above.
  gc_cp3_traces_engineering_rule = "{ resource.${local.gc_cp3_engineering},resource.is_alloy=\"false\" }"
  gc_cp3_traces_application_rule = "{ resource.cluster=\"container-platform-octo-nonlive\",resource.namespace=\"jake-hello-world-dev\" }"

  # Grafana pads the inside of the outer braces. Capture the braces, not the padding.
  gc_cp3_selector_padding = "/(^\\{)\\s+|\\s+(\\}$)/"

  # Team rules also constrain Admins. OR the OP grant with any other memberships.
  gc_cp3_sources = local.gc_cp3_enabled ? {
    cp3-logs = {
      type  = "loki"
      url   = grafana_cloud_stack.observability_platform.logs_url
      user  = tostring(grafana_cloud_stack.observability_platform.logs_user_id)
      scope = "logs:read"
      rules = {
        cloud-platform-engineers        = [local.gc_cp3_engineering_rule]
        test-webops                     = [local.gc_cp3_application_rule]
        (local.gc_platform_github_team) = ["{ cluster=~\".+\" }"]
      }
    }
    cp3-metrics = {
      type  = "prometheus"
      url   = grafana_cloud_stack.observability_platform.prometheus_remote_endpoint
      user  = local.gc_cp3_mimir_user
      scope = "metrics:read"
      rules = {
        cloud-platform-engineers        = [local.gc_cp3_engineering_rule]
        test-webops                     = [local.gc_cp3_application_rule]
        (local.gc_platform_github_team) = ["{ __name__=~\".+\" }"]
      }
    }
    cp3-traces = {
      type  = "tempo"
      url   = "${trimsuffix(grafana_cloud_stack.observability_platform.traces_url, "/")}/tempo"
      user  = tostring(grafana_cloud_stack.observability_platform.traces_user_id)
      scope = "traces:read"
      rules = {
        cloud-platform-engineers        = [local.gc_cp3_traces_engineering_rule]
        test-webops                     = [local.gc_cp3_traces_application_rule]
        (local.gc_platform_github_team) = ["{ resource.cluster=~\".+\" }"]
      }
    }
  } : {}
  gc_cp3_readers = { for slug, team in grafana_team.cp3 : slug => team if slug != local.gc_platform_github_team }
}

# Keep these teams out of the AWS and GitHub data source grants.
resource "grafana_team" "cp3" {
  for_each = toset(flatten([for source in local.gc_cp3_sources : keys(source.rules)]))
  provider = grafana.stack

  name = each.key
}

resource "grafana_team_external_group" "cp3" {
  for_each = grafana_team.cp3
  provider = grafana.stack

  team_id = each.value.id
  groups  = ["@ministryofjustice/${each.key}"]
}

resource "grafana_role_assignment_item" "cp3_explorer" {
  for_each = local.gc_cp3_readers
  provider = grafana.stack

  role_uid = data.grafana_role.platform-explorer[0].uid
  team_id  = each.value.id
}

# The provider can look up a single UID but cannot enumerate alternative read paths.
data "http" "gc_cp3_inventory" {
  count = local.gc_cp3_enabled ? 1 : 0

  url             = "${local.gc_cp3_api}/datasources"
  request_headers = local.gc_cp3_headers

  lifecycle {
    precondition {
      condition     = grafana_cloud_stack.observability_platform.id == "1907875" && local.gc_cp3_api == "https://mojobservabilityproduction.grafana.net/api"
      error_message = "Only the OP production stack can manage CP access."
    }
    postcondition {
      # GET /api/datasources is not paginated and defaults to a limit of 5000.
      condition = self.status_code == 200 && length(jsondecode(self.response_body)) < 5000 && anytrue([
        for source in jsondecode(self.response_body) : source.type == "loki" && source.readOnly
      ])
      error_message = "Cannot verify a complete inventory including Cloud Loki."
    }
    postcondition {
      condition = anytrue([
        for source in jsondecode(self.response_body) : source.uid == "grafanacloud-prom" && source.type == "prometheus" && source.readOnly
      ])
      error_message = "Cannot verify the Cloud-provisioned customer Mimir source."
    }
    postcondition {
      condition = anytrue([
        for source in jsondecode(self.response_body) : source.uid == local.gc_pdc_usage_datasource_uid && source.type == "prometheus" && source.readOnly
      ])
      error_message = "Cannot verify the Cloud usage source required for PDC rotation."
    }
    postcondition {
      condition = anytrue([
        for source in jsondecode(self.response_body) : source.type == "tempo" && source.readOnly
      ])
      error_message = "Cannot verify the Cloud-provisioned traces source."
    }
    postcondition {
      condition = alltrue([
        for source in jsondecode(self.response_body) : source.type == local.gc_cp3_sources[source.uid].type && !source.readOnly
        if contains(keys(local.gc_cp3_sources), source.uid)
      ])
      error_message = "A dedicated CP3 data source UID conflicts with an existing source."
    }
  }
}

locals {
  gc_cp3_inventory = local.gc_cp3_enabled ? {
    for source in jsondecode(data.http.gc_cp3_inventory[0].response_body) : source.uid => {
      type = source.type
      url  = source.url
    }
    if contains(["loki", "prometheus", "tempo"], source.type) && !contains(keys(local.gc_cp3_sources), source.uid)
  } : {}
  gc_cp3_cloud_traces = local.gc_cp3_enabled ? [
    for source in jsondecode(data.http.gc_cp3_inventory[0].response_body) : source.uid if source.type == "tempo" && source.readOnly
  ][0] : null
}

# The list endpoint omits basicAuthUser. Cloud's default uses an internal NLB,
# so identify customer aliases by tenant, not by the public query URL.
data "http" "gc_cp3_prometheus" {
  for_each = { for uid, source in local.gc_cp3_inventory : uid => source if source.type == "prometheus" }

  url             = "${local.gc_cp3_api}/datasources/uid/${urlencode(each.key)}"
  request_headers = local.gc_cp3_headers

  lifecycle {
    postcondition {
      condition = self.status_code == 200 && try(alltrue([
        for source in [jsondecode(self.response_body)] :
        source.uid == each.key && source.type == "prometheus" && source.basicAuth && (
          tostring(source.basicAuthUser) == local.gc_cp3_mimir_user ?
          # The PDC grant would conflict with authoritative permissions. Stop if usage is repointed.
          each.key != local.gc_pdc_usage_datasource_uid :
          source.name == each.key && source.url == each.value.url && (
            (
              each.key == local.gc_pdc_usage_datasource_uid && source.readOnly &&
              can(regex("^https://[a-z0-9-]+[.]grafana[.]net/api/prom/?$", source.url)) &&
              can(regex("^[1-9][0-9]*$", source.basicAuthUser))
              ) || (
              each.key == local.gc_cp3_ml_uid && source.readOnly == false && source.access == "proxy" &&
              source.url == "https://machine-learning-prod-gb-south-1.grafana.net/machine-learning/predict" &&
              tostring(source.basicAuthUser) == grafana_cloud_stack.observability_platform.id
            )
          )
        )
      ]), false)
      error_message = "Unclassified Prometheus source ${each.key}. Review endpoint, tenant and dependencies before changing permissions."
    }
  }
}

locals {
  # Every other Loki and Tempo source reads the tenants Alloy writes to.
  gc_cp3_admin_sources = merge(
    { for uid, source in local.gc_cp3_inventory : uid => source.type if contains(["loki", "tempo"], source.type) },
    { for uid, details in data.http.gc_cp3_prometheus : uid => "prometheus"
      if tostring(jsondecode(details.response_body).basicAuthUser) == local.gc_cp3_mimir_user
    }
  )
}

# Empty authoritative grants remove Viewer, Editor, direct and team permissions. Admin retains access.
resource "grafana_data_source_permission" "cp3_admin" {
  for_each = local.gc_cp3_admin_sources
  provider = grafana.stack

  datasource_uid  = each.key
  datasource_type = each.value
  depends_on      = [data.http.gc_cp3_prometheus]
}

# CAP selectors override team LBAC. Give each source its own single-scope credential.
resource "grafana_cloud_access_policy" "cp3_read" {
  for_each = local.gc_cp3_sources
  provider = grafana.cloud

  name   = "${grafana_cloud_stack.observability_platform.slug}-${each.key}-read"
  region = grafana_cloud_stack.observability_platform.region_slug
  scopes = [each.value.scope]

  realm {
    type       = "stack"
    identifier = grafana_cloud_stack.observability_platform.id
  }
}

resource "grafana_data_source" "cp3" {
  for_each = local.gc_cp3_sources
  provider = grafana.stack

  uid                 = each.key
  name                = each.key
  type                = each.value.type
  url                 = each.value.url
  basic_auth_enabled  = true
  basic_auth_username = each.value.user

  depends_on = [grafana_data_source_permission.cp3_admin]
}

resource "grafana_data_source_config_lbac_rules" "cp3" {
  for_each = local.gc_cp3_sources
  provider = grafana.stack

  datasource_uid = grafana_data_source.cp3[each.key].uid
  rules = jsonencode({
    for slug, team in grafana_team.cp3 : team.team_uid => each.value.rules[slug]
  })

  lifecycle {
    precondition {
      condition     = length(local.gc_cp3_clusters) > 0 && alltrue([for cluster in local.gc_cp3_clusters : can(regex("^(cloud|container)-platform-[a-z0-9-]+$", cluster))])
      error_message = "Only literal Cloud Platform and Container Platform cluster names can enter the selectors."
    }
  }
}

# Query without a matching team rule would grant unrestricted access.
data "http" "gc_cp3_rules" {
  for_each = local.gc_cp3_sources

  url             = "${local.gc_cp3_api}/datasources/uid/${each.key}/lbac/teams"
  request_headers = local.gc_cp3_headers
  depends_on      = [grafana_data_source_config_lbac_rules.cp3]

  lifecycle {
    postcondition {
      condition = self.status_code == 200 && {
        # Grafana's LBAC API documents both spellings of the team UID.
        for rule in jsondecode(self.response_body).rules : try(rule.teamUid, rule.teamUId) => [
          for selector in tolist(rule.rules) : replace(selector, local.gc_cp3_selector_padding, "$1$2")
        ]
        } == {
        for uid, rules in jsondecode(grafana_data_source_config_lbac_rules.cp3[each.key].rules) : uid => [
          for selector in rules : replace(selector, local.gc_cp3_selector_padding, "$1$2")
        ]
      }
      error_message = "Unexpected team LBAC rules for ${each.key}. Do not grant Query."
    }
  }
}

# Traces LBAC is public preview and Grafana applies the rules only when the
# stack has the teamHttpHeadersTempo feature toggle. Without it, a reader with
# Query would see every trace, so cp3-traces stays Admin-only.
data "http" "gc_cp3_features" {
  count = local.gc_cp3_enabled ? 1 : 0

  url             = "${local.gc_cp3_api}/frontend/settings"
  request_headers = local.gc_cp3_headers
}

locals {
  gc_cp3_traces_lbac   = local.gc_cp3_enabled && try(jsondecode(data.http.gc_cp3_features[0].response_body).featureToggles.teamHttpHeadersTempo, false) == true
  gc_cp3_query_sources = [for uid, source in local.gc_cp3_sources : uid if source.type != "tempo" || local.gc_cp3_traces_lbac]
}

check "gc_cp3_traces_lbac" {
  assert {
    condition     = !local.gc_cp3_enabled || local.gc_cp3_traces_lbac
    error_message = "Grafana does not report traces LBAC (teamHttpHeadersTempo) on this stack, so cp3-traces stays Admin-only."
  }
}

resource "grafana_data_source_permission" "cp3_query" {
  for_each = local.gc_cp3_sources
  provider = grafana.stack

  datasource_uid  = grafana_data_source_config_lbac_rules.cp3[each.key].datasource_uid
  datasource_type = each.value.type
  dynamic "permissions" {
    for_each = contains(local.gc_cp3_query_sources, each.key) ? local.gc_cp3_readers : {}
    content {
      team_id    = permissions.value.id
      permission = "Query"
    }
  }

  depends_on = [data.http.gc_cp3_rules]
}

locals {
  # Grafana Cloud apps have fixed roles outside the provider's managed grants and team LBAC.
  gc_cp3_app_query = { permission = "Query", actions = ["datasources:query", "datasources:read"] }
  gc_cp3_app_write = { permission = "Query", actions = concat(local.gc_cp3_app_query.actions, ["datasources:write"]) }
  gc_cp3_app_roles = {
    for app, grant in {
      grafana-agento11y-app             = local.gc_cp3_app_query
      grafana-asserts-app               = local.gc_cp3_app_query
      grafana-knowledgegraph-datasource = local.gc_cp3_app_query
      grafana-sigil-app                 = local.gc_cp3_app_query
      synthetic-monitoring-datasource   = local.gc_cp3_app_query
      grafana-llm-app                   = local.gc_cp3_app_write
      grafana-slo-app                   = local.gc_cp3_app_write
      grafana-assistant-app = {
        permission = "Query"
        actions    = concat(local.gc_cp3_app_write.actions, ["datasources.permissions:read", "datasources.permissions:write"])
      }
      grafana-irm-app = {
        permission = "Query"
        actions    = concat(local.gc_cp3_app_query.actions, ["datasources.caching:read"])
      }
      grafana-ml-app = {
        permission = "Edit"
        actions    = concat(local.gc_cp3_app_write.actions, ["datasources:delete"])
      }
      } : "extsvc:${app}:permissions" => {
      userLogin  = "sa-1-extsvc-${app}"
      permission = grant.permission
      actions    = toset(grant.actions)
    }
  }
}

# The provider ignores fixed and inherited grants. Reject unexpected effective readers too.
data "http" "gc_cp3_access" {
  for_each = merge(local.gc_cp3_admin_sources, { for uid, source in local.gc_cp3_sources : uid => source.type })

  url             = "${local.gc_cp3_api}/access-control/datasources/${urlencode(each.key)}?ds_type=${each.value}"
  request_headers = local.gc_cp3_headers
  depends_on      = [grafana_data_source_permission.cp3_admin, grafana_data_source_permission.cp3_query]

  lifecycle {
    postcondition {
      condition = self.status_code == 200 && try(
        sort([
          for grant in jsondecode(self.response_body) :
          grant.isManaged == true && grant.isInherited == false && grant.permission == "Query" ? tostring(grant.teamId) : "unexpected"
          if try(grant.builtInRole, "") != "Admin" && try(grant.isServiceAccount, false) != true
        ]) == sort([for team in local.gc_cp3_readers : tostring(team.team_id) if contains(local.gc_cp3_query_sources, each.key)]) &&
        # Apps can be absent. Keying by role rejects duplicates; an unknown role fails the lookup.
        alltrue(values({
          for grant in jsondecode(self.response_body) : grant.roleName => (
            grant.isManaged == false && grant.isInherited == false && {
              userLogin  = grant.userLogin
              permission = grant.permission
              actions    = toset(grant.actions)
            } == local.gc_cp3_app_roles[grant.roleName]
          ) if try(grant.builtInRole, "") != "Admin" && try(grant.isServiceAccount, false) == true
        })),
        false
      )
      error_message = "Unexpected access on ${each.key}. Review team grants, inherited roles and Grafana app permissions before enabling collection."
    }
  }
}

# Plan-time evidence: Grafana app service accounts hold fixed roles outside
# team LBAC and appear on every source, including cp3-traces. gc_cp3_access
# enforces the pinned roles after apply; this reports differences on the Cloud
# traces source before then, without blocking unrelated plans.
data "http" "gc_cp3_traces_apps" {
  count = local.gc_cp3_enabled ? 1 : 0

  url             = "${local.gc_cp3_api}/access-control/datasources/${urlencode(local.gc_cp3_cloud_traces)}?ds_type=tempo"
  request_headers = local.gc_cp3_headers
}

locals {
  gc_cp3_traces_app_roles = local.gc_cp3_enabled ? try({
    for grant in jsondecode(data.http.gc_cp3_traces_apps[0].response_body) : grant.roleName => grant...
    if try(grant.builtInRole, "") != "Admin" && try(grant.isServiceAccount, false) == true
  }, null) : {}
  gc_cp3_traces_unexpected_apps = local.gc_cp3_traces_app_roles == null ? ["(unreadable)"] : sort([
    for role, grants in local.gc_cp3_traces_app_roles : role
    if length(grants) != 1 || !try(grants[0].isManaged == false && grants[0].isInherited == false && {
      userLogin  = grants[0].userLogin
      permission = grants[0].permission
      actions    = toset(grants[0].actions)
    } == local.gc_cp3_app_roles[role], false)
  ])
}

check "gc_cp3_traces_apps" {
  assert {
    condition     = length(local.gc_cp3_traces_unexpected_apps) == 0
    error_message = "Grafana app roles on the Cloud traces source differ from the pinned set: ${join(", ", local.gc_cp3_traces_unexpected_apps)}. Review them before the post-apply access check runs."
  }
}
