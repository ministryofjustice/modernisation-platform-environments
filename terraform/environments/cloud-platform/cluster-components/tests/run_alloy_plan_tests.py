"""Plan the Alloy collectors and render both pinned charts without installing anything."""

import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]
OCTO = "container-platform-octo-nonlive"
EVIDENCE = "https://github.com/ministryofjustice/observability-platform/issues/123#issuecomment-456"
ALLOY_NAMESPACE = "grafana-alloy"


def fixture(directory):
    cluster = directory / "cluster-components"
    cluster.mkdir()
    (directory / "accounts.json").symlink_to(ROOT.parent / "accounts.json")
    for name in ("locals.tf", "grafana-alloy.tf", "grafana-alloy-network-policy.tf", "templates"):
        (cluster / name).symlink_to(ROOT / name)
    (cluster / "main.tf").write_text("""
variable "enable_amp_adot" { default = true }
variable "enable_cloudwatch_observability" { default = false }
locals {
  environment_management = { account_ids = { observability-platform-production = "000000000001" } }
}
output "alloy_releases" {
  value = { for name, release in helm_release.alloy : name => {
    repository = release.repository
    chart      = release.chart
    version    = release.version
    namespace  = release.namespace
    values     = release.values
  } }
}
output "alloy_release_info" {
  value = try(kubernetes_config_map_v1.alloy_release_info[0].data, null)
}
output "alloy_network_policy" {
  value = try(kubernetes_manifest.alloy_app_metrics[0].manifest, null)
}
resource "helm_release" "kube_state_metrics" {
  count = 0
  name  = "test"
  chart = "test"
}
""")
    # A template referencing helm_release directly is deferred until apply.
    # Render the planned inputs in a separate plan using the same Helm provider.
    render = cluster / "render"
    render.mkdir()
    (render / "main.tf").write_text(r"""
variable "releases" {}
data "helm_template" "alloy" {
  for_each   = var.releases
  name       = each.key
  namespace  = each.value.namespace
  repository = each.value.repository
  chart      = each.value.chart
  version    = each.value.version
  values     = each.value.values
}
output "alloy_values" {
  value = { for name, release in var.releases : name => yamldecode(release.values[0]) }
}
output "alloy_rbac" {
  value = { for name, render in data.helm_template.alloy : name => {
    for doc in [for part in split("\n---\n", render.manifest) : yamldecode("${part}\n")] :
    doc.kind => doc if contains(["Role", "RoleBinding", "ClusterRole", "ClusterRoleBinding"], doc.kind)
  } }
}
""")
    (cluster / "plan.tftest.hcl").write_text("""
mock_provider "kubernetes" {}
mock_provider "aws" {}
mock_provider "time" {
  override_resource {
    target          = time_sleep.alloy_pod_identity
    override_during = plan
    values          = { id = "2026-01-01T00:00:00Z" }
  }
}
override_resource {
  target = helm_release.alloy
}
run "pilot" {
  command = plan
}
run "render" {
  command = plan
  module { source = "./render" }
  variables { releases = run.pilot.alloy_releases }
}
""")
    env = {"PATH": os.environ["PATH"], "HOME": str(directory), "TF_INPUT": "0"}
    subprocess.run(["terraform", "init", "-backend=false", f"-plugin-dir={ROOT}/.terraform/providers"],
                   cwd=cluster, env=env, stdout=subprocess.DEVNULL, check=True)
    return cluster, env


def expected_resources(flags):
    logs, metrics = flags["pod_logs"], flags["pod_metrics"]
    collectors = ["alloy-node", "alloy-receiver"] + ["alloy-cluster"] * metrics + ["alloy-events"] * logs
    resources = {"kubernetes_namespace_v1.alloy[0]", "aws_iam_role.alloy[0]", "aws_iam_role_policy.alloy[0]",
                 "time_sleep.alloy_pod_identity[0]"}
    resources |= {f'{kind}["{name}"]' for name in collectors
                  for kind in ("aws_eks_pod_identity_association.alloy", "helm_release.alloy")}
    if metrics:
        resources |= {"kubernetes_config_map_v1.alloy_release_info[0]", "kubernetes_manifest.alloy_app_metrics[0]"}
    return resources, set(collectors)


def check_rbac(values, rendered, flags):
    """Least privilege per collector: read-only, no Secrets, ConfigMaps or nodes/proxy."""
    def rule(resource, group="", verbs=("list", "watch")):
        return {"apiGroups": [group], "resources": [resource], "verbs": list(verbs)}

    node = [rule("pods", verbs=("get", "list", "watch")) if flags["pod_logs"] else rule("pods")]
    if flags["pod_metrics"]:
        node.extend([rule("nodes"), rule("nodes/metrics", verbs=("get",))])
    if flags["pod_logs"]:
        node.append(rule("pods/log", verbs=("get",)))
    expected = {
        "alloy-node": node,
        "alloy-cluster": [rule("pods"), rule("services"), rule("endpointslices", "discovery.k8s.io"),
                          {"nonResourceURLs": ["/metrics"], "verbs": ["get"]}],
        "alloy-events": [rule("events")],
        "alloy-receiver": [rule("pods"), rule("replicasets", "apps")],
    }
    for name, release in values.items():
        rbac = release["rbac"]
        objects = rendered[name]
        assert set(objects) == {"ClusterRole", "ClusterRoleBinding"}, (name, objects)
        role, binding = objects["ClusterRole"], objects["ClusterRoleBinding"]
        assert role["metadata"]["name"] == name and "aggregationRule" not in role, role
        assert binding["roleRef"] == {"apiGroup": "rbac.authorization.k8s.io", "kind": "ClusterRole", "name": name}, binding
        assert binding["subjects"] == [{"kind": "ServiceAccount", "name": name, "namespace": ALLOY_NAMESPACE}], binding
        rules = role["rules"]
        assert rbac["rules"] and rbac["clusterRules"] and rules == rbac["rules"] + rbac["clusterRules"], (name, rules)
        assert rules == [rule("namespaces"), *expected[name]], (name, rules)
        assert release["alloy"]["stabilityLevel"] == "public-preview"
        assert release["serviceAccount"]["name"] == name
        service = release["service"]
        assert service["enabled"] == (name == "alloy-receiver") and service["type"] == "ClusterIP", (name, service)
        assert release["alloy"]["clustering"]["enabled"] == (name == "alloy-cluster")
        controller = release["controller"]
        assert controller["type"] == {"alloy-node": "daemonset", "alloy-cluster": "statefulset"}.get(name, "deployment")
        assert controller.get("replicas", 1) == {"alloy-cluster": 2, "alloy-receiver": 2}.get(name, 1), (name, controller)
        # No host access: grafana-alloy stays on the restricted pod security standard.
        assert "hostPath" not in json.dumps(release) and "hostNetwork" not in json.dumps(release), name
        ingress = release["networkPolicy"]["ingress"]
        assert ingress[0] == {"from": [{"podSelector": {"matchLabels": {
            "app.kubernetes.io/name": "alloy", "app.kubernetes.io/instance": "alloy-cluster"}}}],
            "ports": [{"port": 12345, "protocol": "TCP"}]}, (name, ingress)
        assert len(ingress) == 1 + (name == "alloy-receiver"), (name, ingress)


def check_cadvisor_devices(node):
    """Exercise the rendered cAdvisor filters with the metric@device pairs Alloy matches."""
    rules = node.split('prometheus.relabel "cadvisor" {')[1].split('} // prometheus.relabel "cadvisor"')[0]
    filesystem, = re.findall(r'regex = "(container_fs_[^"]+@[^"]+)"', rules)
    network, = re.findall(r'regex = "(container_network_[^"]+@[^"]+)"', rules)
    for device in ("mmcblk0p1", "/dev/nvme0n1", "rbd0", "sda", "vda", "xvda", "dasda", "overlay_123"):
        assert re.fullmatch(filesystem, f"container_fs_usage_bytes@{device}"), (device, filesystem)
    assert not re.fullmatch(filesystem, "container_fs_usage_bytes@tmpfs"), filesystem
    assert re.fullmatch(network, "container_network_receive_bytes_total@eth0"), network
    assert not re.fullmatch(network, "container_network_receive_bytes_total@eni0123456789"), network


def check_network_policy(policy):
    """Only alloy-cluster, only to a port named metrics, only in app-baseline namespaces."""
    assert policy["apiVersion"] == "networking.k8s.aws/v1alpha1" and policy["kind"] == "ClusterNetworkPolicy", policy
    spec = policy["spec"]
    assert spec["tier"] == "Admin" and spec["priority"] == 100, spec
    assert spec["subject"] == {"namespaces": {"matchLabels": {"container-platform/managed-by": "app-baseline"}}}, spec
    assert set(spec) == {"tier", "priority", "subject", "ingress"}, spec
    rule, = spec["ingress"]
    assert rule["action"] == "Accept" and rule["ports"] == [{"namedPort": "metrics"}], rule
    assert rule["from"] == [{"pods": {
        "namespaceSelector": {"matchLabels": {"kubernetes.io/metadata.name": ALLOY_NAMESPACE}},
        "podSelector": {"matchLabels": {"app.kubernetes.io/name": "alloy", "app.kubernetes.io/instance": "alloy-cluster"}},
    }}], rule


class Planner:
    def __init__(self, directory):
        self.directory = directory
        self.cluster, self.env = fixture(directory)
        self.config = json.loads((ROOT.parent / "business-units.json").read_text())
        self.flags = self.config["business_units"]["octo"]["alloy_pilot"]["nonlive"]

    def plan(self, workspace=OCTO, blocked=False):
        """Return the planned resource addresses and outputs, or check the activation gate failed."""
        (self.directory / "business-units.json").write_text(json.dumps(self.config))
        result = subprocess.run(["terraform", "test", "-json", "-verbose"], cwd=self.cluster,
                                env=self.env | {"TF_WORKSPACE": workspace}, capture_output=True, text=True)
        events = [json.loads(line) for line in result.stdout.splitlines()]
        errors = [e["diagnostic"] for e in events if e["type"] == "diagnostic" and e["diagnostic"]["severity"] == "error"]
        if blocked:
            assert result.returncode and errors, errors
            assert all(e["summary"] == "Resource precondition failed" and "access_verification" in e["detail"] for e in errors), errors
            return None
        assert result.returncode == 0, (result.stderr, errors)
        planned, rendered = [e["test_plan"] for e in events if e["type"] == "test_plan"]
        changes = planned.get("resource_changes", [])
        assert all(c["change"]["actions"] == ["create"] for c in changes), changes
        outputs = {k: v["after"] for plan in (planned, rendered) for k, v in plan["output_changes"].items()}
        return {c["address"] for c in changes}, outputs

    def octo(self):
        """Plan OCTO with the current flags and check every collector."""
        addresses, outputs = self.plan()
        resources, collectors = expected_resources(self.flags)
        assert addresses == resources, {"missing": resources - addresses, "unexpected": addresses - resources}
        values = outputs["alloy_values"]
        assert set(values) == collectors, values.keys()
        check_rbac(values, outputs["alloy_rbac"], self.flags)
        configs = {name: release["alloy"]["configMap"]["content"] for name, release in values.items()}
        policy = outputs["alloy_network_policy"]
        if self.flags["pod_metrics"]:
            check_cadvisor_devices(configs["alloy-node"])
            check_network_policy(policy)
        else:
            assert policy is None
        self.outputs = outputs
        return configs


def check(directory):
    planner = Planner(directory)
    flags = planner.flags
    workspaces = json.loads((ROOT.parent / "accounts.json").read_text())["accounts"] + [
        "cloud-platform-development", "cloud-platform-preproduction", "cloud-platform-nonlive",
        "cloud-platform-live", "ephemeral-test",
    ]
    assert OCTO in workspaces
    configs = planner.octo()
    for workspace in workspaces:
        if workspace != OCTO:
            assert planner.plan(workspace)[0] == set(), workspace
    print(f"Committed configuration: {len(expected_resources(flags)[0])} creates in {OCTO} "
          f"({', '.join(sorted(configs))}) with least-privilege RBAC; 0 changes in {len(workspaces) - 1} other workspaces")
    flags.update(pod_logs=False, pod_metrics=False, access_verification="")
    addresses, outputs = planner.plan()
    assert not addresses and not outputs["alloy_rbac"]
    print("OCTO both off: 0 changes")
    for logs, metrics in [(True, False), (False, True), (True, True)]:
        flags.update(pod_logs=logs, pod_metrics=metrics)
        flags.pop("access_verification", None)
        planner.plan(blocked=True)
        for invalid in ("", "   ", "not-evidence"):
            flags["access_verification"] = invalid
            planner.plan(blocked=True)
        flags["access_verification"] = EVIDENCE
        configs = planner.octo()
        print(f"OCTO logs={logs} metrics={metrics}: missing/empty/whitespace/malformed blocked; valid link: "
              f"{len(expected_resources(flags)[0])} creates ({', '.join(sorted(configs))}), least-privilege RBAC"
              + (", ClusterNetworkPolicy selectors and named port verified" if metrics else ""))
    for workspace in workspaces:
        if workspace != OCTO:
            assert planner.plan(workspace)[0] == set(), workspace
    print(f"Both on with valid link: 0 changes in {len(workspaces) - 1} other workspaces")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp:
        check(Path(tmp))
