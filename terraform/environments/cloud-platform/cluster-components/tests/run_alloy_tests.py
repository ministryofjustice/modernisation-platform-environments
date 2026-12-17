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


class Metrics(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4")
        self.end_headers()
        for ns, (pod, _) in PODS.items():
            for uid, phase in [("id", "Running"), ("stale", "Failed")]:
                labels = f'namespace="{ns}",pod="{pod}",uid="{uid}",phase="{phase}",owner="spoof",cluster="spoof",service_name="spoof"'
                self.wfile.write(f'kube_pod_status_phase{{{labels}}} 1\nother_metric{{{labels}}} 1\n'.encode())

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
    assert ('prometheus.scrape "' in config) == metrics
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
    assert metrics and all(line.startswith("kube_pod_status_phase{") for line in metrics), metrics

    def labels(lines):
        return {frozenset(re.findall(r'(\w+)="([^"]+)"', line)) for line in lines}

    expected_logs, expected_metrics = set(), set()
    for ns, (pod, containers) in PODS.items():
        service = {"example-dev": "example", "monitoring": "metrics"}.get(ns, pod)
        common = dict(cluster=CLUSTER, namespace=ns, pod=pod, service_name=service)
        if ns == "example-dev":
            common.update(TENANT)
        expected_metrics.add(frozenset(dict(common, phase="Running").items()))
        for container in containers:
            expected_logs.add(frozenset(dict(common, container=container, is_alloy=str(ns == ALLOY_NAMESPACE).lower()).items()))
    assert labels(event["labels"] for event in logs) == expected_logs, logs
    assert labels(metrics) == expected_metrics, metrics
    print("Application, system, monitoring and Alloy logs reached the sink unchanged with trusted labels.")
    print("Only discovered pod phases reached the metrics sink.")


if __name__ == "__main__":
    main()
