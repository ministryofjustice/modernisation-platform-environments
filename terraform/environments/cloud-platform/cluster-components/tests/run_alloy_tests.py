"""Exercise the pilot filters with real Alloy, local inputs and echo receivers only."""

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
NAMESPACES = ["jake-hello-world-dev", "jake-hello-world-staging"]
LABELS = dict(cluster=CLUSTER, service_name="jake-hello-world", business_unit="octo",
              product="sample", environment="test", is_production="false", owner="team")


class Metrics(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200)
        self.send_header("Content-Type", "text/plain; version=0.0.4")
        self.end_headers()
        for ns in [*NAMESPACES, "outside"]:
            for pod in ["hello", "missing-owner", "unknown"]:
                labels = f'namespace="{ns}",pod="{pod}",uid="id",phase="Running",owner="spoof",cluster="spoof",service_name="spoof"'
                self.wfile.write(f'kube_pod_status_phase{{{labels}}} 1\nother_metric{{{labels}}} 1\n'.encode())

    def log_message(self, *_):
        pass


def target(directory, namespace, pod):
    path = directory / f"{namespace}-{pod}.log"
    probe = '127.0.0.1 - - [01/Jan/2026:00:00:00 +0000] "GET /?cp3-alloy-probe HTTP/1.1" 200 12 "-" "cp3-alloy-probe" "-"'
    path.write_text(f'ordinary log\n{probe.replace("GET /?", "GET /other?")}\n{probe}\n')
    metadata = {
        "namespace": namespace, "pod_name": pod, "pod_uid": "id",
        "pod_label_app": "jake-hello-world", "pod_container_port_number": "8080",
        "namespace_label_container_platform_bu": "octo",
        "namespace_label_container_platform_product": "sample",
        "namespace_label_container_platform_environment": "test",
        "namespace_label_container_platform_is_production": "false",
        "namespace_label_container_platform_owner": "team" if pod == "hello" else "",
    }
    fields = {f"__meta_kubernetes_{k}": v for k, v in metadata.items()}
    fields.update(__path__=str(path), cluster="spoof", owner="spoof", namespace="spoof")
    return "{" + ", ".join(f'{key} = {json.dumps(value)}' for key, value in fields.items()) + "}"


def run(directory, port):
    inputs = {"cluster": CLUSTER, "namespaces": NAMESPACES, "metrics": True, "logs": True}
    expression = f'jsonencode(templatefile("{TEMPLATE}", jsondecode({json.dumps(json.dumps(inputs))})))'
    result = subprocess.check_output(["terraform", "console"], input=expression + "\n", cwd=directory, text=True)
    config = json.loads(json.loads(result))
    path = directory / "test.alloy"
    path.write_text(config)
    subprocess.run(["alloy", "validate", "--stability.level=public-preview", path], check=True)

    # Substitute only discovery, the log reader and endpoints. Keep the actual pipeline rules.
    targets = [target(directory, ns, pod) for ns in [*NAMESPACES, "outside"] for pod in ["hello", "missing-owner"]]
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
    assert len(logs) == 2 and all(event["entry"] == "cp3-alloy-probe" for event in logs), logs
    assert metrics and all(line.startswith("kube_pod_status_phase{") for line in metrics), metrics

    def labels(lines):
        return {frozenset(re.findall(r'(\w+)="([^"]+)"', line)) for line in lines}

    assert labels(event["labels"] for event in logs) == {frozenset(dict(LABELS, namespace=ns).items()) for ns in NAMESPACES}, logs
    assert labels(metrics) == {frozenset(dict(LABELS, namespace=ns, pod="hello", phase="Running").items()) for ns in NAMESPACES}, metrics
    print("Only the synthetic probe and matching pod phases reached the sinks, with trusted labels.")


if __name__ == "__main__":
    main()
