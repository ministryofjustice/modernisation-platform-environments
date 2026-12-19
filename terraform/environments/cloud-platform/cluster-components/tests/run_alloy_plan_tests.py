"""Check the Alloy activation gate with real workspace locals and mock providers."""

import json
import os
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
OCTO = "container-platform-octo-nonlive"
EVIDENCE = "https://github.com/ministryofjustice/observability-platform/issues/123#issuecomment-456"


def fixture(directory):
    cluster = directory / "cluster-components"
    cluster.mkdir()
    (directory / "accounts.json").symlink_to(ROOT.parent / "accounts.json")
    for name in ("locals.tf", "grafana-alloy.tf", "templates"):
        (cluster / name).symlink_to(ROOT / name)
    (cluster / "main.tf").write_text("""
variable "enable_amp_adot" { default = false }
variable "enable_cloudwatch_observability" { default = false }
locals {
  environment_management = { account_ids = { observability-platform-production = "000000000001" } }
}
output "alloy_values" {
  value = try(yamldecode(helm_release.alloy[0].values[0]), null)
}
resource "helm_release" "kube_state_metrics" {
  count = 0
  name  = "test"
  chart = "test"
}
""")
    (cluster / "plan.tftest.hcl").write_text("""
mock_provider "kubernetes" {}
mock_provider "aws" {}
mock_provider "helm" {}
mock_provider "time" {}
run "pilot" {
  command = plan
}
""")
    env = {"PATH": os.environ["PATH"], "HOME": str(directory), "TF_INPUT": "0"}
    subprocess.run(["terraform", "init", "-backend=false", f"-plugin-dir={ROOT}/.terraform/providers"],
                   cwd=cluster, env=env, stdout=subprocess.DEVNULL, check=True)
    return cluster, env


def check_rbac(values, flags):
    """Least privilege: nodes/metrics and /metrics, never nodes/proxy or Secrets."""
    rbac = values["rbac"]
    rules = rbac["clusterRules"] + rbac["rules"]
    resources = {r for rule in rules for r in rule.get("resources", [])}
    assert not resources & {"nodes/proxy", "secrets", "services/proxy", "pods/exec"} and "*" not in str(rules), rules
    expected = {"namespaces", "pods"}
    if flags["pod_metrics"]:
        expected |= {"nodes", "nodes/metrics", "services", "endpointslices"}
        assert {"nonResourceURLs": ["/metrics"], "verbs": ["get"]} in rbac["clusterRules"], rules
    else:
        assert not any("nonResourceURLs" in rule for rule in rules), rules
    if flags["pod_logs"]:
        expected |= {"pods/log", "events"}
    assert resources == expected, (resources, expected)
    assert all(set(rule["verbs"]) <= {"get", "list", "watch"} for rule in rules), rules
    assert values["alloy"]["stabilityLevel"] == "public-preview"


def check(directory):
    cluster, env = fixture(directory)
    config = json.loads((ROOT.parent / "business-units.json").read_text())
    flags = config["business_units"]["octo"]["alloy_pilot"]["nonlive"]
    workspaces = json.loads((ROOT.parent / "accounts.json").read_text())["accounts"] + [
        "cloud-platform-development", "cloud-platform-preproduction", "cloud-platform-nonlive",
        "cloud-platform-live", "ephemeral-test",
    ]
    assert OCTO in workspaces

    def plan(workspace, blocked=False, additions=0):
        (directory / "business-units.json").write_text(json.dumps(config))
        result = subprocess.run(["terraform", "test", "-json", "-verbose"], cwd=cluster,
                                env=env | {"TF_WORKSPACE": workspace}, capture_output=True, text=True)
        events = [json.loads(line) for line in result.stdout.splitlines()]
        errors = [e["diagnostic"] for e in events if e["type"] == "diagnostic" and e["diagnostic"]["severity"] == "error"]
        if blocked:
            assert result.returncode and len(errors) == 1, errors
            assert errors[0]["summary"] == "Resource precondition failed" and "access_verification" in errors[0]["detail"], errors
            return
        assert result.returncode == 0, (result.stderr, errors)
        planned, = [e["test_plan"] for e in events if e["type"] == "test_plan"]
        changes = planned.get("resource_changes", [])
        assert len(changes) == additions and all(c["change"]["actions"] == ["create"] for c in changes), changes
        if additions:
            check_rbac(planned["output_changes"]["alloy_values"]["after"], flags)

    for workspace in workspaces:
        plan(workspace, additions=6 if workspace == OCTO else 0)
    print(f"Committed configuration: 6 creates with least-privilege RBAC in {OCTO}, 0 changes in {len(workspaces) - 1} other workspaces")
    flags.update(pod_logs=False, pod_metrics=False, access_verification="")
    plan(OCTO)
    print("OCTO both off: 0 changes")
    for logs, metrics in [(True, False), (False, True), (True, True)]:
        flags.update(pod_logs=logs, pod_metrics=metrics)
        flags.pop("access_verification", None)
        plan(OCTO, blocked=True)
        for invalid in ("", "   ", "not-evidence"):
            flags["access_verification"] = invalid
            plan(OCTO, blocked=True)
        flags["access_verification"] = EVIDENCE
        plan(OCTO, additions=6)
        print(f"OCTO logs={logs} metrics={metrics}: missing/empty/whitespace/malformed blocked; valid link: 6 creates with least-privilege RBAC")
    for workspace in workspaces:
        if workspace != OCTO:
            plan(workspace)
    print(f"Both on with valid link: 0 changes in {len(workspaces) - 1} other workspaces")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(tmp))
