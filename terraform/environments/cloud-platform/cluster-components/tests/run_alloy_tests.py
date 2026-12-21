"""Exercise the OCTO collector with real Alloy, local inputs and echo receivers only."""

from http.server import BaseHTTPRequestHandler, HTTPServer
import json
from pathlib import Path
import re
import socket
import subprocess
import tempfile
from threading import Thread


TEMPLATE = Path(__file__).resolve().parents[1] / "templates/grafana-alloy.alloy.tftpl"
CLUSTER = "container-platform-octo-nonlive"
ALLOY_NAMESPACE = "grafana-alloy"
PODS = {
    "example-dev": ("web", ["app", "sidecar"]),
    "kube-system": ("dns", ["dns"]),
    "monitoring": ("exporter", ["exporter"]),
    ALLOY_NAMESPACE: ("collector", ["load-credential", "alloy"]),
}
TENANT = dict(business_unit="octo", product="sample", environment="test", is_production="false", owner="team")
LINE = '{"message":"ordinary log","cluster":"other","namespace":"spoof","owner":"spoof","is_alloy":"false"}'
EMPTY_NAMESPACE = "scaled-to-zero"
NAMESPACES = {"items": [
    {"metadata": {"labels": {
        "kubernetes.io/metadata.name": EMPTY_NAMESPACE, "container-platform/bu": "octo",
        "container-platform/product": "sample", "container-platform/environment": "test",
        "container-platform/is-production": "false", "container-platform/owner": "team",
        "cluster": "spoof", "owner": "spoof",
    }}},
    {"metadata": {"labels": {"kubernetes.io/metadata.name": "monitoring", "owner": "spoof"}}},
]}


def samples():
    """Yield KSM name, object labels and expected enrichment (None means drop)."""
    for ns, (pod, _) in PODS.items():
        service = {"example-dev": "example", "monitoring": "metrics"}.get(ns, pod)
        extra = dict(service_name=service)
        if ns == "example-dev":
            extra.update(TENANT)
        yield "kube_pod_status_phase", dict(namespace=ns, pod=pod, uid="id", phase="Running"), extra

    pod = dict(namespace="example-dev", pod="web", uid="id")
    extra = TENANT | {"service_name": "example"}
    yield "kube_pod_status_ready", pod | {"condition": "true"}, extra
    yield "kube_pod_status_phase", pod | {"uid": "stale", "phase": "Failed"}, None
    for prefix in ("kube_pod_container_", "kube_pod_init_container_"):
        container = pod | {"container": "app"}
        yield prefix + "status_ready", container, extra
        yield prefix + "status_restarts_total", container, extra
        for reason in ("CrashLoopBackOff", "ImagePullBackOff", "ContainerCreating"):
            yield prefix + "status_waiting_reason", container | {"reason": reason}, extra if reason != "ContainerCreating" else None
        for kind in ("requests", "limits"):
            for resource, unit in (("cpu", "core"), ("memory", "byte"), ("ephemeral_storage", "byte")):
                labels = container | dict(resource=resource, unit=unit)
                yield prefix + "resource_" + kind, labels, extra if resource != "ephemeral_storage" else None
        yield prefix + "status_terminated_reason", container | {"reason": "Error"}, None

    for suffix in ("spec_replicas", "status_replicas_available", "status_replicas_unavailable",
                   "status_replicas_ready", "status_replicas_updated"):
        yield "kube_deployment_" + suffix, dict(namespace=EMPTY_NAMESPACE, deployment="web"), TENANT
    for outcome in ("complete", "failed"):
        yield "kube_job_" + outcome, dict(namespace=EMPTY_NAMESPACE, job_name="batch", condition="true"), TENANT
    yield "kube_job_complete", dict(namespace="deleted", job_name="stale", condition="true"), None
    for ns, tenant in ((EMPTY_NAMESPACE, TENANT), ("monitoring", {})):
        yield "kube_persistentvolumeclaim_status_phase", dict(namespace=ns, persistentvolumeclaim="data", phase="Bound"), tenant
    yield "kube_node_status_condition", dict(node="worker", condition="Ready", status="true"), {}
    yield "kube_persistentvolume_status_phase", dict(persistentvolume="vol", phase="Bound"), {}
    yield "kube_node_status_capacity", dict(node="worker", resource="cpu", unit="core"), None
    yield "kube_persistentvolume_capacity_bytes", dict(persistentvolume="vol"), None
    yield "kube_pod_labels", pod, None
    yield "kube_namespace_labels", dict(namespace=EMPTY_NAMESPACE), None


class Metrics(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/api/v1/namespaces":
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(json.dumps(NAMESPACES).encode())
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4")
        self.end_headers()
        spoof = dict.fromkeys([*TENANT, "cluster", "namespace", "service_name", "is_alloy",
                               "label_container_platform_owner", "annotation_owner"], "spoof")
        for name, identity, _ in samples():
            labels = ",".join(f'{k}="{v}"' for k, v in (spoof | identity).items())
            self.wfile.write(f"{name}{{{labels}}} 1\n".encode())

    def log_message(self, *_):
        pass


def target(directory, namespace, pod, container):
    path = directory / f"{namespace}-{pod}-{container}.log"
    path.write_text(LINE + "\n")
    metadata = {
        "namespace": namespace, "pod_name": pod, "pod_uid": "id",
        "pod_container_name": container, "pod_label_container_platform_owner": "spoof",
        "pod_label_is_alloy": "false", "pod_label_namespace": "spoof",
    }
    if namespace == "example-dev":
        metadata.update(pod_label_app="example", pod_container_port_number="9000",
                        namespace_label_container_platform_bu="octo",
                        namespace_label_container_platform_product="sample",
                        namespace_label_container_platform_environment="test",
                        namespace_label_container_platform_is_production="false",
                        namespace_label_container_platform_owner="team")
    if namespace == "monitoring":
        metadata.update(pod_label_app_kubernetes_io_name="metrics")
    fields = {f"__meta_kubernetes_{k}": v for k, v in metadata.items()}
    fields.update(__path__=str(path), cluster="spoof", owner="spoof", namespace="spoof", is_alloy="spoof")
    return "{" + ", ".join(f'{key} = {json.dumps(value)}' for key, value in fields.items()) + "}"


def render(directory, logs, metrics):
    inputs = {"cluster": CLUSTER, "alloy_namespace": ALLOY_NAMESPACE, "metrics": metrics, "logs": logs}
    expression = f'jsonencode(templatefile("{TEMPLATE}", jsondecode({json.dumps(json.dumps(inputs))})))'
    result = subprocess.check_output(["terraform", "console"], input=expression + "\n", cwd=directory, text=True)
    config = json.loads(json.loads(result))
    path = directory / "test.alloy"
    path.write_text(config)
    stability = "public-preview" if metrics else "generally-available"
    subprocess.run(["alloy", "validate", f"--stability.level={stability}", path], check=True)
    assert ('loki.source.kubernetes "' in config) == logs
    assert config.count('prometheus.scrape "') == int(metrics)
    assert ("https://kubernetes.default.svc/api/v1/namespaces" in config) == metrics
    return config


def run(directory, port):
    render(directory, logs=True, metrics=False)
    render(directory, logs=False, metrics=True)
    config = render(directory, logs=True, metrics=True)
    path = directory / "test.alloy"

    # Substitute only discovery, the log reader and endpoints. Keep the actual pipeline rules.
    targets = [target(directory, ns, pod, container) for ns, (pod, containers) in PODS.items() for container in containers]
    targets.append(target(directory, "", "missing-namespace", "app"))
    config = config[config.index('discovery.relabel "workload"'):config.index('local.file "metrics_user"')]
    config = config.replace("discovery.kubernetes.pilot.targets", "[" + ",".join(targets) + "]")
    config = config.replace("loki.source.kubernetes", "loki.source.file")
    config = re.sub(r'local.file "logs_user".*?(?=prometheus.scrape)', '', config, flags=re.S)
    config = config.replace("kube-state-metrics.monitoring.svc:8080", f"127.0.0.1:{port}")
    config = re.sub(r'remote.http "namespaces" \{.*?\n\}', f'''remote.http "namespaces" {{
  url = "http://127.0.0.1:{port}/api/v1/namespaces"
}}''', config, flags=re.S)
    config = config.replace('"60s"', '"1s"\n  scrape_timeout = "1s"')
    config = config.replace("loki.write.", "loki.echo.").replace("prometheus.remote_write.", "prometheus.echo.")
    assert "https://" not in config and "kube-state-metrics.monitoring" not in config
    path.write_text(config + '\nlogging { format = "json" }\nloki.echo "production" {}\nprometheus.echo "production" {}\n')
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        address = f"127.0.0.1:{listener.getsockname()[1]}"
    with subprocess.Popen(["alloy", "run", "--disable-reporting", f"--server.http.listen-addr={address}",
                           "--stability.level=public-preview", path], cwd=directory, stdout=subprocess.PIPE,
                          stderr=subprocess.STDOUT, text=True) as process:
        try:
            # The Prometheus scrape manager reloads targets on a five-second interval.
            output, _ = process.communicate(timeout=12)
        except subprocess.TimeoutExpired:
            process.terminate()
            output, _ = process.communicate(timeout=10)
    assert process.returncode == 0, output
    return [json.loads(line) for line in output.splitlines() if line.startswith("{")]


def main():
    with tempfile.TemporaryDirectory() as directory, HTTPServer(("127.0.0.1", 0), Metrics) as server:
        thread = Thread(target=server.serve_forever)
        thread.start()
        try:
            events = run(Path(directory), server.server_port)
        finally:
            server.shutdown()
            thread.join()
    logs = [event for event in events if event["msg"] == "received log entry"]
    metrics = [line for event in events if event["msg"] == "received metrics"
               for line in event["metrics"].splitlines() if line and not line.startswith("#")]
    assert len(logs) == sum(len(containers) for _, containers in PODS.values())
    assert all(event["entry"] == LINE for event in logs), logs
    assert metrics

    def labels(lines):
        return {frozenset(re.findall(r'(\w+)="([^"]+)"', line)) for line in lines}

    expected_logs = set()
    for ns, (pod, containers) in PODS.items():
        service = {"example-dev": "example", "monitoring": "metrics"}.get(ns, pod)
        common = dict(cluster=CLUSTER, namespace=ns, pod=pod, service_name=service)
        if ns == "example-dev":
            common.update(TENANT)
        for container in containers:
            expected_logs.add(frozenset(dict(common, container=container, is_alloy=str(ns == ALLOY_NAMESPACE).lower()).items()))
    assert labels(event["labels"] for event in logs) == expected_logs, logs
    expected_metrics = set()
    for name, identity, extra in samples():
        if extra is not None:
            identity.pop("uid", None)
            expected_metrics.add((name, frozenset((identity | extra | {"cluster": CLUSTER}).items())))
    actual = {(line.split("{")[0], frozenset(re.findall(r'(\w+)="([^"]+)"', line))) for line in metrics}
    assert actual == expected_metrics, {"missing": expected_metrics - actual, "unexpected": actual - expected_metrics}
    print("Application, system, monitoring and Alloy logs reached the sink unchanged with trusted labels.")
    print(f"{len({name for name, _ in actual})} KSM families: exact pod, empty-namespace and cluster label sets verified.")


if __name__ == "__main__":
    main()
