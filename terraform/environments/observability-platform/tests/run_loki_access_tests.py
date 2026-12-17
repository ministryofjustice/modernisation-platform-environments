"""Check the production Loki and SSO configuration with mocked Terraform providers only."""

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
QUERY = [{"teamId": team, "permission": "Query", "isManaged": True, "isInherited": False} for team in READERS.values()]
INVENTORY = [
    {"uid": "grafanacloud-logs", "type": "loki", "readOnly": True},
    {"uid": "other-logs", "type": "loki", "readOnly": False},
    {"uid": "cp3-logs", "type": "loki", "readOnly": False},
    {"uid": "grafanacloud-usage", "type": "prometheus", "readOnly": True},
]
CLUSTERS = sorted(json.loads((ROOT.parent / "cloud-platform/accounts.json").read_text())["accounts"] + [
    "cloud-platform-development", "cloud-platform-preproduction", "cloud-platform-nonlive", "cloud-platform-live",
])
RULES = {
    f"uid-{ENGINEERS}": ['{cluster=~"' + "|".join(CLUSTERS) + '",namespace=~".+",namespace!="grafana-alloy",is_alloy="false"}'],
    f"uid-{APPLICATION}": ['{cluster="container-platform-octo-nonlive",namespace="jake-hello-world-dev",is_alloy="false"}'],
    f"uid-{OP}": ['{cluster=~".+"}'],
}
EXPECTED_RUNS = {
    "development", "production", "missing_cloud_source", "missing_team_rule", "disconnected_after_update",
    "viewer", "other_source", "inherited", "extra_team",
}


def fixture(directory):
    # Retain the real team gate, role mapping and cluster inventory. Omit unrelated AWS modules.
    sso = (ROOT / "grafana-cloud-sso.tf").read_text()
    sso = re.sub(r'(?ms)^module ".*?^}\n', '', sso)
    sso = re.sub(r'data\.aws_secretsmanager_secret_version\.\w+\.secret_string', '"synthetic"', sso)
    tenants = (ROOT / "grafana-cloud-tenant-environment-configurations.tf").read_text()
    tenants = tenants.split("# Amazon Managed Service for Prometheus workspaces")[0]
    loki = (ROOT / "grafana-cloud-loki.tf").read_text().replace(
        "grafana_cloud_stack.observability_platform", "local.stack"
    ).replace("grafana_cloud_stack_service_account_token.terraform.key", 'local.stack.key')
    # Keep the dependency graph and post-update credential check but never execute a real provisioner.
    bootstrap = (ROOT / "grafana-cloud-loki-bootstrap.tf").read_text()
    loki += re.sub(r'(?ms)^  provisioner "local-exec" \{.*?^  \}\n', '', bootstrap)
    (directory / "main.tf").write_text(sso + tenants + loki + """
variable "environment" { default = "production" }
locals {
  environment = var.environment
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
  }
}
""")
    (directory / "versions.tf").write_text((ROOT / "versions.tf").read_text())


def scenarios():
    rules = [{"teamUid": uid, "rules": selectors} for uid, selectors in RULES.items()]
    rules[0]["teamUId"] = rules[0].pop("teamUid")
    responses = {
        "gc_loki_inventory[0]": INVENTORY,
        "gc_loki_rules[0]": {"rules": rules},
        "gc_loki_connected[0]": {"secureJsonFields": {"basicAuthPassword": True}},
        'gc_loki_access["cp3-logs"]': [ADMIN, *QUERY],
        'gc_loki_access["grafanacloud-logs"]': [ADMIN],
        'gc_loki_access["other-logs"]': [ADMIN],
    }
    source = """
mock_provider "grafana" { alias = "stack" }
mock_provider "grafana" { alias = "cloud" }
mock_provider "github" {}
mock_provider "http" {}
"""
    for slug, number in TEAMS.items():
        source += f"""
override_resource {{
  target = grafana_team.loki["{slug}"]
  values = {{ id = "1:{number}", team_id = {number}, team_uid = "uid-{slug}" }}
}}
"""
    for target, value in responses.items():
        source += override(target, value)
    source += """
run "development" {
  variables { environment = "development" }
}
run "production" {}
"""
    for name, target, value in [
        ("missing_cloud_source", "gc_loki_inventory[0]", INVENTORY[1:]),
        ("missing_team_rule", "gc_loki_rules[0]", {"rules": rules[:1]}),
        ("disconnected_after_update", "gc_loki_connected[0]", {"secureJsonFields": {}}),
        ("viewer", 'gc_loki_access["grafanacloud-logs"]', [ADMIN, {"builtInRole": "Viewer", "permission": "Query"}]),
        ("other_source", 'gc_loki_access["other-logs"]', [ADMIN, *QUERY]),
        ("inherited", 'gc_loki_access["cp3-logs"]', [ADMIN, *QUERY, {"isInherited": True, "permission": "Query"}]),
        ("extra_team", 'gc_loki_access["cp3-logs"]', [ADMIN, *QUERY, QUERY[0] | {"teamId": 42}]),
    ]:
        source += f'run "{name}" {{\n  command = plan\n{override(target, value)}  expect_failures = [data.http.{target}]\n}}\n'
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
        assert not any("loki" in key for key in state)
        return
    grants = {v["datasource_uid"]: v["permissions"] for k, v in state.items() if k.startswith("grafana_data_source_permission.")}
    assert set(grants) == {"cp3-logs", "grafanacloud-logs", "other-logs"}
    assert not grants["grafanacloud-logs"] and not grants["other-logs"]
    assert len(grants["cp3-logs"]) == 2
    assert {(g["team_id"], g["permission"]) for g in grants["cp3-logs"]} == {(f"1:{n}", "Query") for n in READERS.values()}
    for slug, number in TEAMS.items():
        sync = state[f'grafana_team_external_group.loki["{slug}"]']
        assert sync["groups"] == [f"@ministryofjustice/{slug}"] and sync["team_id"] == f"1:{number}"
    lbac = state["grafana_data_source_config_lbac_rules.loki[0]"]
    assert lbac["datasource_uid"] == "cp3-logs" and json.loads(lbac["rules"]) == RULES
    check_visibility(json.loads(lbac["rules"]))
    source = state["grafana_data_source.loki[0]"]
    assert source["type"] == "loki" and source["basic_auth_enabled"] and source["basic_auth_username"] == "123"
    assert not source["secure_json_data_encoded"]
    assert "terraform_data.gc_loki_bootstrap[0]" in state
    policy = state["grafana_cloud_access_policy.loki_read[0]"]
    assert policy["scopes"] == ["logs:read"] and policy["realm"][0]["identifier"] == "1907875"


def check_visibility(rules):
    # Grafana unions the selectors of all matching teams, including for Admins.
    def visible(teams, labels):
        def matches(matcher):
            key, operator, value = re.fullmatch(r'(\w+)(=~|!=|=)"([^"]*)"', matcher).groups()
            actual = labels.get(key, "")
            if operator == "=~":
                return re.fullmatch(value, actual) is not None
            return (value == actual) == (operator == "=")

        return any(all(matches(item) for item in selector[1:-1].split(","))
                   for team in teams for selector in rules[f"uid-{team}"])

    for cluster in CLUSTERS:
        for namespace in ("jake-hello-world-dev", "jake-hello-world-staging", "kube-system", "monitoring", "grafana-alloy"):
            alloy = namespace == "grafana-alloy"
            labels = dict(cluster=cluster, namespace=namespace, is_alloy=str(alloy).lower())
            assert visible([ENGINEERS], labels) == (not alloy)
            assert visible([APPLICATION], labels) == (cluster == "container-platform-octo-nonlive" and namespace == "jake-hello-world-dev")
            assert visible([OP, ENGINEERS], labels)
            assert not visible([ENGINEERS, APPLICATION], dict(cluster=cluster, namespace=namespace))
            assert not visible([ENGINEERS, APPLICATION], labels | {"cluster": "unrelated"})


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
            raise AssertionError([event["diagnostic"]["detail"] for event in events if event["type"] == "diagnostic"] or result.stderr)
        completed = [e["test_run"] for e in events if e["type"] == "test_run" and e["test_run"]["progress"] == "complete"]
        outcomes = {run["run"]: run["status"] for run in completed}
        if len(completed) != len(EXPECTED_RUNS) or outcomes != dict.fromkeys(EXPECTED_RUNS, "pass"):
            raise AssertionError(f"Incomplete or failed Terraform runs: {outcomes}")
        states = {e["@testrun"]: e["test_state"]["root_module"]["resources"]
                  for e in events if e["type"] == "test_state" and e["@testrun"] in {"development", "production"}}
        assert set(states) == {"development", "production"}
        for name, resources in states.items():
            check_state(name, resources)
        for name, status in outcomes.items():
            print(f"{name}: {status}")


if __name__ == "__main__":
    main()
