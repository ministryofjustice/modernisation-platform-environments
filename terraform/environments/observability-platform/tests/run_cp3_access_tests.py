"""Check production CP3 sources, permissions, LBAC and SSO with mocked providers only."""

import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
ENGINEERS = "cloud-platform-engineers"
APPLICATION = "test-webops"
OP = "observability-platform"
READERS = {ENGINEERS: 11, APPLICATION: 12}
TEAMS = READERS | {OP: 13}
ADMIN = {"builtInRole": "Admin", "permission": "Admin"}
QUERY = [{"teamId": team, "permission": "Query", "isManaged": True, "isInherited": False, "isServiceAccount": False}
         for team in READERS.values()]
LOGS = "cp3-logs"
METRICS = "cp3-metrics"
TRACES = "cp3-traces"
USAGE = "grafanacloud-usage"
CUSTOMER = "grafanacloud-prom"
ML = "grafanacloud-ml-metrics"
MIMIR_URL = "https://metrics.example.invalid/api/prom"
MIMIR_INTERNAL = "https://prometheus-prod-55-prod-gb-south-1-local-nlb.internal.grafana.net/api/prom"
PREDICTIONS = "https://machine-learning-prod-gb-south-1.grafana.net/machine-learning/predict"
LOKI_URL = "https://logs.example.invalid"
TRACES_URL = "https://traces.example.invalid"
CLOUD_TRACES = "grafanacloud-traces"
INVENTORY = [
    dict(uid="grafanacloud-logs", type="loki", readOnly=True, url=LOKI_URL),
    dict(uid="other-logs", type="loki", readOnly=False, url="https://other.example.invalid"),
    dict(uid=CUSTOMER, type="prometheus", readOnly=True, url=MIMIR_INTERNAL),
    dict(uid="other-prom", type="prometheus", readOnly=False, url="https://another-alias.example.invalid/query"),
    dict(uid=USAGE, type="prometheus", readOnly=True, url="https://usage-test.grafana.net/api/prom"),
    dict(uid=ML, type="prometheus", readOnly=False, url=PREDICTIONS),
    dict(uid="octo-amp", type="grafana-amazonprometheus-datasource", readOnly=False, url="https://amp.example.invalid"),
    dict(uid=CLOUD_TRACES, type="tempo", readOnly=True, url=TRACES_URL + "/tempo"),
    dict(uid="other-traces", type="tempo", readOnly=False, url="https://other-traces.example.invalid/tempo"),
]
PROM = {s["uid"]: s | dict(name=s["uid"], access="proxy", basicAuth=True, basicAuthUser={USAGE: "789", ML: "1907875"}.get(s["uid"], "456"))
        for s in INVENTORY if s["type"] == "prometheus"}
CLUSTERS = sorted(json.loads((ROOT.parent / "cloud-platform/accounts.json").read_text())["accounts"] + [
    "cloud-platform-development", "cloud-platform-preproduction", "cloud-platform-nonlive", "cloud-platform-live",
])
# Alloy stamps cluster and is_alloy on every log line and metric. Both sources share the team rules.
TEAM_RULES = {
    f"uid-{ENGINEERS}": ['{ cluster=~"' + "|".join(CLUSTERS) + '",namespace!="grafana-alloy",is_alloy="false" }'],
    f"uid-{APPLICATION}": ['{ cluster="container-platform-octo-nonlive",namespace="jake-hello-world-dev",is_alloy="false" }'],
}
LOG_RULES = TEAM_RULES | {f"uid-{OP}": ['{ cluster=~".+" }']}
METRIC_RULES = TEAM_RULES | {f"uid-{OP}": ['{ __name__=~".+" }']}
# Traces rules: resource attributes, at most two conditions, no negation.
TRACE_RULES = {
    f"uid-{ENGINEERS}": ['{ resource.cluster=~"' + "|".join(CLUSTERS) + '",resource.is_alloy="false" }'],
    f"uid-{APPLICATION}": ['{ resource.cluster="container-platform-octo-nonlive",resource.namespace="jake-hello-world-dev" }'],
    f"uid-{OP}": ['{ resource.cluster=~".+" }'],
}
RULES = {LOGS: LOG_RULES, METRICS: METRIC_RULES, TRACES: TRACE_RULES}
TEMPO_LBAC = {"featureToggles": {"teamHttpHeadersTempo": True}}
EXPECTED_RUNS = {
    "development", "production", "missing_cloud_source", "missing_team_rule", "disconnected_after_update",
    "viewer", "other_source", "inherited", "extra_team", "production_plan", "reconcile", "missing_mimir", "missing_usage",
    "usage_points_to_customer", "missing_usage_identity", "unclassified_source", "different_tenant",
    "ml_customer_alias", "ml_wrong_endpoint", "ml_wrong_stack", "ml_wrong_name", "ml_changed_flag",
    "missing_metric_rule", "changed_metric_rule", "metrics_disconnected", "prom_viewer", "other_prom",
    "metrics_inherited", "metrics_extra_team",
    "missing_traces_source", "traces_viewer", "other_traces", "missing_trace_rule", "changed_trace_rule",
    "traces_disconnected", "traces_extra_team", "traces_toggle_off", "traces_unknown_app",
    "missing_team", "duplicate_team", "unknown_app", "app_actions_added", "app_actions_removed", "app_permission",
    "app_login", "app_role", "managed_app", "inherited_app", "fixed_role", "duplicate_app",
}


def fixture(directory):
    # Retain the real team gate, role mapping and cluster inventory. Omit unrelated AWS modules.
    sso = (ROOT / "grafana-cloud-sso.tf").read_text()
    sso = re.sub(r'(?ms)^module ".*?^}\n', '', sso)
    sso = re.sub(r'data\.aws_secretsmanager_secret_version\.\w+\.secret_string', '"synthetic"', sso)
    tenants = (ROOT / "grafana-cloud-tenant-environment-configurations.tf").read_text()
    tenants = tenants.split("# Amazon Managed Service for Prometheus workspaces")[0]
    cp3 = "\n".join((ROOT / f"grafana-cloud-cp3-{part}.tf").read_text() for part in ("access", "ingest", "readers"))
    # Keep the dependencies but never execute real provisioners in the access fixture.
    cp3, removed = re.subn(r'(?ms)^  provisioner "local-exec" \{.*?^  \}\n', '', cp3)
    assert removed == 2
    cp3 = cp3.replace("grafana_cloud_stack.observability_platform", "local.stack")
    cp3 = cp3.replace("grafana_cloud_stack_service_account_token.terraform.key", "local.stack.key")
    cp3 = cp3.replace("data.aws_caller_identity.current.account_id", '"000000000001"')
    cp3 = cp3.replace("data.aws_region.current.region", '"eu-west-2"')
    pdc = (ROOT / "grafana-cloud-pdc-rotator.tf").read_text()
    usage = re.search(r"gc_pdc_usage_datasource_uid\s*=.*", pdc)[0]
    (directory / "main.tf").write_text(sso + tenants + cp3 + "\nlocals {\n  " + usage + "\n}\n" + """
variable "environment" { default = "production" }
locals {
  environment = var.environment
  environment_management = { account_ids = { container-platform-octo-nonlive = "000000000002" } }
  gc_tenants = {}
  gc_cloud_platform_amp = {}
  stack = {
    id = "1907875"
    key = sensitive("synthetic")
    url = "https://mojobservabilityproduction.grafana.net"
    slug = "mojobservabilityproduction"
    region_slug = "prod-gb-south-1"
    logs_user_id = 123
    logs_url = "https://logs.example.invalid"
    prometheus_user_id = 456
    prometheus_remote_endpoint = "https://metrics.example.invalid/api/prom"
    traces_user_id = 321
    traces_url = "https://traces.example.invalid/"
  }
}
""")
    (directory / "versions.tf").write_text((ROOT / "versions.tf").read_text())


def lbac_response(grants):
    rules = [{"teamUid": uid, "rules": selectors} for uid, selectors in grants.items()]
    # Also exercise compact read-back and the alternative spelling of teamUid.
    rules[0]["rules"] = ["{" + selector[1:-1].strip() + "}" for selector in rules[0]["rules"]]
    rules[0]["teamUId"] = rules[0].pop("teamUid")
    return {"rules": rules}


def app_grant(app, *extra_actions, permission="Query"):
    return {
        "isServiceAccount": True, "isManaged": False, "isInherited": False,
        "roleName": f"extsvc:{app}:permissions", "userLogin": f"sa-1-extsvc-{app}",
        "permission": permission, "actions": ["datasources:read", "datasources:query", *extra_actions],
    }


def scenarios():
    ml = app_grant("grafana-ml-app", "datasources:write", "datasources:delete", permission="Edit")
    admin = [
        ADMIN, ml,
        app_grant("grafana-asserts-app"),
        app_grant("grafana-agento11y-app"),
        app_grant("grafana-slo-app", "datasources:write"),
        app_grant("grafana-llm-app", "datasources:write"),
        app_grant("grafana-assistant-app", "datasources:write", "datasources.permissions:read", "datasources.permissions:write"),
        app_grant("synthetic-monitoring-datasource"),
        app_grant("grafana-sigil-app", "datasources:read"),  # Repeated actions count once.
        app_grant("grafana-irm-app", "datasources.caching:read"),
    ]
    readers = [*admin, *QUERY]

    def changed_ml(**changes):
        return [grant | changes if grant is ml else grant for grant in readers]

    responses = {
        "gc_cp3_inventory[0]": INVENTORY,
        **{f'gc_cp3_prometheus["{uid}"]': value for uid, value in PROM.items()},
        **{f'gc_cp3_access["{uid}"]': admin for uid in ("grafanacloud-logs", "other-logs", "other-prom", CLOUD_TRACES, "other-traces")},
        "gc_cp3_features[0]": TEMPO_LBAC,
        "gc_cp3_traces_apps[0]": admin,
        f'gc_cp3_access["{CUSTOMER}"]': [*admin, app_grant("grafana-knowledgegraph-datasource")],
    }
    for source_uid, grants in RULES.items():
        responses[f'gc_cp3_rules["{source_uid}"]'] = lbac_response(grants)
        responses[f'gc_cp3_connected["{source_uid}"]'] = {"secureJsonFields": {"basicAuthPassword": True}}
        responses[f'gc_cp3_access["{source_uid}"]'] = readers
    source = """
mock_provider "grafana" { alias = "stack" }
mock_provider "grafana" { alias = "cloud" }
override_data {
  target = data.grafana_role.platform-explorer[0]
  values = { uid = "stable-explorer-role" }
}
mock_provider "github" {}
mock_provider "http" {}
mock_provider "aws" {
  mock_resource "aws_secretsmanager_secret" {
    defaults = { arn = "arn:aws:secretsmanager:eu-west-2:000000000001:secret:grafana-cloud/ingest/container-platform-octo-nonlive-ABC123" }
  }
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:eu-west-2:000000000001:key/00000000-0000-0000-0000-000000000000" }
  }
}
"""
    for slug, number in TEAMS.items():
        source += f"""
override_resource {{
  target = grafana_team.cp3["{slug}"]
  values = {{ id = "1:{number}", team_id = {number}, team_uid = "uid-{slug}" }}
}}
"""
    for number, slug in enumerate([*TEAMS, "cloud-platform", "modernisation-platform"], 1):
        source += f"""
override_data {{
  target = data.github_team.gc["{slug}"]
  values = {{ id = "{number}" }}
}}
"""
    for target, value in responses.items():
        source += override(target, value)
    source += """
run "development" {
  variables { environment = "development" }
}
run "production_plan" {
  command = plan
}
run "production" {}
"""
    # The next inventory includes our editable sources. Neither should become Admin-only.
    connected = INVENTORY + [
        dict(uid=LOGS, type="loki", readOnly=False, url=LOKI_URL),
        dict(uid=METRICS, type="prometheus", readOnly=False, url=MIMIR_URL),
        dict(uid=TRACES, type="tempo", readOnly=False, url=TRACES_URL + "/tempo"),
    ]
    source += 'run "reconcile" {\n  command = plan\n' + override("gc_cp3_inventory[0]", connected) + '}\n'
    source += 'run "ml_customer_alias" {\n  command = plan\n'
    source += override('gc_cp3_prometheus["grafanacloud-ml-metrics"]', PROM[ML] | {"basicAuthUser": "456"}) + '}\n'
    viewer = [*admin, {"builtInRole": "Viewer", "permission": "Query"}]
    inherited = [*readers, {"isInherited": True, "permission": "Query"}]
    unexpected = [*readers, QUERY[0] | {"teamId": 42}]
    unrelated = "https://other.example.invalid/api/prom"
    # Dropping the marker would expose unmarked and pre-change series.
    changed_metrics = METRIC_RULES | {f"uid-{ENGINEERS}": [METRIC_RULES[f"uid-{ENGINEERS}"][0].replace(',is_alloy="false"', "")]}
    changed_traces = TRACE_RULES | {f"uid-{ENGINEERS}": [TRACE_RULES[f"uid-{ENGINEERS}"][0].replace(',resource.is_alloy="false"', "")]}
    # Without the Tempo LBAC toggle, Grafana would not filter traces: the source stays Admin-only.
    # Check blocks only warn in plans; terraform test reports them as expected failures.
    source += ('run "traces_toggle_off" {\n  command = plan\n' + override("gc_cp3_features[0]", {"featureToggles": {}})
               + override(f'gc_cp3_access["{TRACES}"]', admin) + '  expect_failures = [check.gc_cp3_traces_lbac]\n}\n')
    # Plan-time evidence only: an unreviewed app on the Cloud traces source fails the check, not the plan.
    source += ('run "traces_unknown_app" {\n  command = plan\n' + override("gc_cp3_traces_apps[0]", [*admin, app_grant("unreviewed-app")])
               + '  expect_failures = [check.gc_cp3_traces_apps]\n}\n')
    for name, target, value in [
        ("missing_cloud_source", "gc_cp3_inventory[0]", INVENTORY[1:]),
        ("missing_team_rule", 'gc_cp3_rules["cp3-logs"]', {"rules": []}),
        ("disconnected_after_update", 'gc_cp3_connected["cp3-logs"]', {"secureJsonFields": {}}),
        ("viewer", 'gc_cp3_access["grafanacloud-logs"]', viewer),
        ("other_source", 'gc_cp3_access["other-logs"]', readers),
        ("inherited", 'gc_cp3_access["cp3-logs"]', inherited),
        ("extra_team", 'gc_cp3_access["cp3-logs"]', unexpected),
        ("missing_team", 'gc_cp3_access["cp3-logs"]', [*admin, QUERY[0]]),
        ("duplicate_team", 'gc_cp3_access["cp3-logs"]', [*readers, QUERY[0]]),
        ("unknown_app", 'gc_cp3_access["other-prom"]', [*admin, app_grant("unreviewed-app")]),
        ("app_actions_added", 'gc_cp3_access["cp3-logs"]', changed_ml(actions=[*ml["actions"], "datasources.permissions:write"])),
        ("app_actions_removed", 'gc_cp3_access["cp3-logs"]', changed_ml(actions=ml["actions"][:-1])),
        ("app_permission", 'gc_cp3_access["cp3-logs"]', changed_ml(permission="Query")),
        ("app_login", 'gc_cp3_access["cp3-logs"]', changed_ml(userLogin="sa-1-extsvc-grafana-slo-app")),
        ("app_role", 'gc_cp3_access["cp3-logs"]', changed_ml(roleName="extsvc:grafana-ml-app:other")),
        ("managed_app", 'gc_cp3_access["cp3-logs"]', changed_ml(isManaged=True)),
        ("inherited_app", 'gc_cp3_access["cp3-logs"]', changed_ml(isInherited=True)),
        ("fixed_role", 'gc_cp3_access["cp3-logs"]', changed_ml(isServiceAccount=False)),
        ("duplicate_app", 'gc_cp3_access["cp3-metrics"]', [*readers, ml]),
        ("missing_mimir", "gc_cp3_inventory[0]", [s for s in INVENTORY if s["uid"] != CUSTOMER]),
        ("missing_usage", "gc_cp3_inventory[0]", [s for s in INVENTORY if s["uid"] != USAGE]),
        ("usage_points_to_customer", 'gc_cp3_prometheus["grafanacloud-usage"]', PROM[USAGE] | {"basicAuthUser": "456"}),
        ("missing_usage_identity", 'gc_cp3_prometheus["grafanacloud-usage"]', PROM[USAGE] | {"basicAuthUser": ""}),
        ("different_tenant", 'gc_cp3_prometheus["grafanacloud-prom"]', PROM[CUSTOMER] | {"basicAuthUser": "789"}),
        ("ml_wrong_stack", 'gc_cp3_prometheus["grafanacloud-ml-metrics"]', PROM[ML] | {"basicAuthUser": "1234567"}),
        ("ml_wrong_name", 'gc_cp3_prometheus["grafanacloud-ml-metrics"]', PROM[ML] | {"name": "other"}),
        ("ml_changed_flag", 'gc_cp3_prometheus["grafanacloud-ml-metrics"]', PROM[ML] | {"readOnly": True}),
        ("ml_wrong_endpoint", 'gc_cp3_prometheus["grafanacloud-ml-metrics"]', PROM[ML] | {"url": MIMIR_INTERNAL}),
        ("unclassified_source", 'gc_cp3_prometheus["other-prom"]', PROM["other-prom"] | {"url": unrelated, "basicAuthUser": "789"}),
        ("missing_metric_rule", 'gc_cp3_rules["cp3-metrics"]', lbac_response({f"uid-{OP}": METRIC_RULES[f"uid-{OP}"]})),
        ("changed_metric_rule", 'gc_cp3_rules["cp3-metrics"]', lbac_response(changed_metrics)),
        ("metrics_disconnected", 'gc_cp3_connected["cp3-metrics"]', {"secureJsonFields": {}}),
        ("prom_viewer", 'gc_cp3_access["grafanacloud-prom"]', viewer),
        ("other_prom", 'gc_cp3_access["other-prom"]', readers),
        ("metrics_inherited", 'gc_cp3_access["cp3-metrics"]', inherited),
        ("metrics_extra_team", 'gc_cp3_access["cp3-metrics"]', unexpected),
        ("missing_traces_source", "gc_cp3_inventory[0]", [s for s in INVENTORY if s["uid"] != CLOUD_TRACES]),
        ("traces_viewer", f'gc_cp3_access["{CLOUD_TRACES}"]', viewer),
        ("other_traces", 'gc_cp3_access["other-traces"]', readers),
        ("missing_trace_rule", f'gc_cp3_rules["{TRACES}"]', lbac_response({f"uid-{OP}": TRACE_RULES[f"uid-{OP}"]})),
        ("changed_trace_rule", f'gc_cp3_rules["{TRACES}"]', lbac_response(changed_traces)),
        ("traces_disconnected", f'gc_cp3_connected["{TRACES}"]', {"secureJsonFields": {}}),
        ("traces_extra_team", f'gc_cp3_access["{TRACES}"]', unexpected),
    ]:
        source += f'run "{name}" {{\n  command = plan\n{override(target, value)}'
        if name in {"unclassified_source", "ml_wrong_endpoint"}:
            source += override("gc_cp3_inventory[0]", [s | {"url": value["url"]} if s["uid"] == value["uid"] else s for s in INVENTORY])
        source += f'  expect_failures = [data.http.{target}]\n}}\n'
    return source


def override(target, value):
    return f"""
override_data {{
  target = data.http.{target}
  values = {{ status_code = 200, response_body = {json.dumps(json.dumps(value))} }}
}}
"""


def check_state(name, resources):
    state = {item["address"]: item["values"] for item in resources}
    existing = {"cloud-platform", "modernisation-platform"}
    slugs = existing | (READERS.keys() if name == "production" else set())
    assert {v["slug"] for k, v in state.items() if k.startswith("data.github_team.gc")} == slugs | {"observability-platform"}
    assert {v["name"] for k, v in state.items() if k.startswith("grafana_team.platform-query")} == existing
    mapping = state["grafana_sso_settings.github"]["oauth2_settings"][0]["role_attribute_path"]
    assert mapping.startswith("contains(groups[*], '@ministryofjustice/observability-platform') && 'Admin'")
    assert all(f"contains(groups[*], '@ministryofjustice/{slug}') && 'None'" in mapping for slug in slugs)
    if name == "development":
        assert not any("cp3" in key for key in state)
        return
    grants = {v["datasource_uid"]: v["permissions"] for k, v in state.items() if k.startswith("grafana_data_source_permission.")}
    # The writer gains traces:write in place; the existing token follows its policy.
    assert sorted(state["grafana_cloud_access_policy.cp3_ingest[0]"]["scopes"]) == ["logs:write", "metrics:write", "traces:write"]
    admin_only = {"grafanacloud-logs", "other-logs", CUSTOMER, "other-prom", CLOUD_TRACES, "other-traces"}
    assert set(grants) == admin_only | RULES.keys()
    assert not any(grants[uid] for uid in admin_only)
    for slug, number in TEAMS.items():
        sync = state[f'grafana_team_external_group.cp3["{slug}"]']
        assert sync["groups"] == [f"@ministryofjustice/{slug}"] and sync["team_id"] == f"1:{number}"
    for uid, kind, user, url, scope in [(LOGS, "loki", "123", LOKI_URL, "logs:read"),
                                        (METRICS, "prometheus", "456", MIMIR_URL, "metrics:read"),
                                        (TRACES, "tempo", "321", TRACES_URL + "/tempo", "traces:read")]:
        assert len(grants[uid]) == 2
        assert {(g["team_id"], g["permission"]) for g in grants[uid]} == {(f"1:{n}", "Query") for n in READERS.values()}
        lbac = state[f'grafana_data_source_config_lbac_rules.cp3["{uid}"]']
        assert lbac["datasource_uid"] == uid and json.loads(lbac["rules"]) == RULES[uid]
        (check_trace_visibility if uid == TRACES else check_visibility)(json.loads(lbac["rules"]), uid)
        source = state[f'grafana_data_source.cp3["{uid}"]']
        assert source["type"] == kind and source["basic_auth_enabled"] and source["basic_auth_username"] == user
        assert source["url"] == url and not source["secure_json_data_encoded"]
        assert f'terraform_data.gc_cp3_reader["{uid}"]' in state
        policy = state[f'grafana_cloud_access_policy.cp3_read["{uid}"]']
        assert policy["scopes"] == [scope] and policy["realm"][0]["identifier"] == "1907875"
        assert not policy["realm"][0]["label_policy"]


def check_visibility(rules, uid):
    # Grafana unions the selectors of all matching teams, including for Admins.
    def visible(teams, labels):
        def matches(matcher):
            key, operator, value = re.fullmatch(r'(\w+)(=~|!=|=)"([^"]*)"', matcher).groups()
            actual = labels.get(key, "")
            if operator == "=~":
                return re.fullmatch(value, actual) is not None
            return (value == actual) == (operator == "=")

        return any(all(matches(item) for item in selector[1:-1].strip().split(","))
                   for team in teams for selector in rules[f"uid-{team}"])

    def check(labels, engineers, application):
        assert visible([ENGINEERS], labels) == engineers, (uid, labels)
        assert visible([APPLICATION], labels) == application, (uid, labels)
        assert visible([ENGINEERS, APPLICATION], labels) == (engineers or application), (uid, labels)
        op = ("__name__" if uid == METRICS else "cluster") in labels
        assert visible([OP], labels) == op and visible([OP, ENGINEERS], labels) == (op or engineers), (uid, labels)

    octo = "container-platform-octo-nonlive"
    name = {"__name__": "kube_pod_status_ready"} if uid == METRICS else {}
    for cluster in CLUSTERS:
        for namespace in ("jake-hello-world-dev", "jake-hello-world-staging", "kube-system", "monitoring", "default"):
            labels = name | dict(cluster=cluster, namespace=namespace, is_alloy="false")
            check(labels, True, cluster == octo and namespace == "jake-hello-world-dev")
            # Unmarked series, such as metrics written before the marker, and spoofed markers.
            for marker in ({"is_alloy": "true"}, {"is_alloy": ""}, {"is_alloy": "spoof"}):
                check(labels | marker, False, False)
            check(labels | {"cluster": "unrelated"}, False, False)
        # Alloy's own namespace, telemetry and events are OP only, however they are marked.
        for marker in ("true", "false"):
            check(name | dict(cluster=cluster, namespace="grafana-alloy", is_alloy=marker), False, False)
        check(name | dict(cluster=cluster, is_alloy="true"), False, False)
        # Namespace-less node, kubelet, API server, cluster-scoped KSM and events: engineers only.
        for series in ({"__name__": "kube_node_status_condition", "node": "example"},
                       {"__name__": "apiserver_request_total"},
                       {"__name__": "machine_cpu_cores", "node": "example"},
                       {"__name__": "kube_storageclass_info"},
                       {"job": "kubernetes-events"}):
            labels = series | dict(cluster=cluster, is_alloy="false")
            check(labels, True, False)
            check({k: v for k, v in labels.items() if k != "is_alloy"}, False, False)
        # A forged involved namespace on an event is moved out of the namespace label.
        check(dict(cluster=cluster, is_alloy="false", object_namespace="jake-hello-world-dev"), True, False)
    # The application team sees its own containers, volumes, KSM, events and app metrics, nothing else on its cluster.
    for series in ({"__name__": "container_cpu_usage_seconds_total", "pod": "web"},
                   {"__name__": "kubelet_volume_stats_used_bytes", "persistentvolumeclaim": "data"},
                   {"__name__": "app_requests_total", "exported_namespace": "kube-system"},
                   {"job": "kubernetes-events"}):
        labels = series | dict(cluster=octo, namespace="jake-hello-world-dev", is_alloy="false")
        check(labels, True, True)
        check(labels | {"namespace": "jake-hello-world-staging"}, True, False)
    assert visible([OP, ENGINEERS], {"__name__": "unrelated_metric"}) == (uid == METRICS)
    assert not visible([ENGINEERS, APPLICATION], {"__name__": "unrelated_metric"})


def check_trace_visibility(rules, uid):
    """TraceQL: only resource attributes, and a missing attribute never matches."""
    assert all(len(s[1:-1].split(",")) <= 2 and "!" not in s for selectors in rules.values() for s in selectors), rules

    def visible(teams, attributes):
        def matches(matcher):
            key, operator, value = re.fullmatch(r'resource\.(\w+)(=~|=)"([^"]*)"', matcher).groups()
            if key not in attributes:
                return False
            return re.fullmatch(value, attributes[key]) is not None if operator == "=~" else attributes[key] == value

        return any(all(matches(item) for item in selector[1:-1].strip().split(","))
                   for team in teams for selector in rules[f"uid-{team}"])

    def check(attributes, engineers, application):
        assert visible([ENGINEERS], attributes) == engineers, (uid, attributes)
        assert visible([APPLICATION], attributes) == application, (uid, attributes)
        assert visible([ENGINEERS, APPLICATION], attributes) == (engineers or application), (uid, attributes)
        op = "cluster" in attributes
        assert visible([OP], attributes) == op and visible([OP, ENGINEERS], attributes) == (op or engineers), (uid, attributes)

    octo = "container-platform-octo-nonlive"
    for cluster in CLUSTERS:
        for namespace in ("jake-hello-world-dev", "jake-hello-world-staging", "kube-system", "monitoring", "default"):
            # Alloy sets cluster, namespace, pod and is_alloy on every span from the sending pod.
            attributes = dict(cluster=cluster, namespace=namespace, pod="web", is_alloy="false")
            mine = cluster == octo and namespace == "jake-hello-world-dev"
            check(attributes, True, mine)
            check(attributes | {"cluster": "unrelated"}, False, False)
            # Alloy never writes these. With two conditions, engineers still need the marker and the
            # application team its cluster and namespace; neither can rely on both.
            for marker in ({"is_alloy": "true"}, {"is_alloy": "spoof"}):
                check(attributes | marker, False, mine)
            check({k: v for k, v in attributes.items() if k != "is_alloy"}, False, mine)
        # Alloy marks everything from its own namespace.
        check(dict(cluster=cluster, namespace="grafana-alloy", pod="alloy-receiver-0", is_alloy="true"), False, False)
    check(dict(namespace="jake-hello-world-dev", is_alloy="false"), False, False)


def main():
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        fixture(directory)
        (directory / "access.tftest.hcl").write_text(scenarios())
        env = {"HOME": tmp, "PATH": os.environ["PATH"], "TF_INPUT": "0"}
        plugins = ROOT / ".terraform/providers"
        subprocess.run(["terraform", "init", "-backend=false", f"-plugin-dir={plugins}"], cwd=tmp,
                       env=env, stdout=subprocess.DEVNULL, check=True)
        result = subprocess.run(["terraform", "test", "-verbose", "-json"], cwd=tmp, env=env, capture_output=True, text=True)
        events = [json.loads(line) for line in result.stdout.splitlines()]
        if result.returncode:
            raise AssertionError([(e.get("@testrun"), e["diagnostic"]["summary"], e["diagnostic"]["detail"])
                                  for e in events if e["type"] == "diagnostic"] or result.stderr)
        completed = [e["test_run"] for e in events if e["type"] == "test_run" and e["test_run"]["progress"] == "complete"]
        outcomes = {run["run"]: run["status"] for run in completed}
        if len(completed) != len(EXPECTED_RUNS) or outcomes != dict.fromkeys(EXPECTED_RUNS, "pass"):
            raise AssertionError(f"Incomplete or failed Terraform runs: {outcomes}")
        states = {e["@testrun"]: e["test_state"]["root_module"]["resources"]
                  for e in events if e["type"] == "test_state" and e["@testrun"] in {"development", "production"}}
        assert set(states) == {"development", "production"}
        for name, resources in states.items():
            check_state(name, resources)
        plan, = [e["test_plan"] for e in events if e["type"] == "test_plan" and e["@testrun"] == "production_plan"]
        changes = [(c["address"], c["change"]["actions"]) for c in plan["resource_changes"] if c["mode"] == "managed"]
        creates = [addr for addr, actions in changes if actions == ["create"]]
        updates = [addr for addr, actions in changes if actions == ["update"]]
        assert all(actions in (["create"], ["update"], ["no-op"]) for _, actions in changes)
        assert updates == ["grafana_sso_settings.github"], updates
        print(f"OP production fixture: {len(creates)} add, {len(updates)} change, 0 destroy")
        print("Added:", ", ".join(creates))
        again, = [e["test_plan"] for e in events if e["type"] == "test_plan" and e["@testrun"] == "reconcile"]
        assert all(c["change"]["actions"] == ["no-op"] for c in again.get("resource_changes", []) if c["mode"] == "managed")
        off, = [e["test_plan"] for e in events if e["type"] == "test_plan" and e["@testrun"] == "traces_toggle_off"]
        query = {c["change"]["after"]["datasource_uid"]: c["change"]["after"]["permissions"] for c in off["resource_changes"]
                 if c["address"].startswith("grafana_data_source_permission.cp3_query")}
        assert not query[TRACES] and query[LOGS] and query[METRICS], query
        alias, = [e["test_plan"] for e in events if e["type"] == "test_plan" and e["@testrun"] == "ml_customer_alias"]
        assert any(c["address"] == 'grafana_data_source_permission.cp3_admin["grafanacloud-ml-metrics"]'
                   and c["change"]["actions"] == ["create"] for c in alias["resource_changes"])
        for name, status in outcomes.items():
            print(f"{name}: {status}")


if __name__ == "__main__":
    main()
