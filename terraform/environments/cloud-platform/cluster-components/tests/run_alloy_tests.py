"""Run every planned Alloy collector with real Alloy against local endpoints and echo sinks only.

The configurations are taken from a plan of this root: the real k8s-monitoring
render, the reviewed edits and the trusted stages. Only discovery, the log
reader, credentials, endpoint addresses and intervals are substituted.
"""

import base64
from contextlib import ExitStack
from datetime import datetime, timezone
import gzip
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import socket
import ssl
import subprocess
import tempfile
from threading import Thread
import time
from urllib.error import URLError
from urllib.request import Request, urlopen

from run_alloy_plan_tests import Planner

CLUSTER = "container-platform-octo-nonlive"
ALLOY_NAMESPACE = "grafana-alloy"
OTLP_GATEWAY = "https://prod-gb-south-1-otlp-gateway.eu-west-2.vpce.grafana.net/otlp"
STACK_ID = "1907875"
TOKEN = "synthetic-service-account-token"
NODE = "worker"
TENANT = dict(business_unit="octo", product="sample", environment="test", is_production="false", owner="team")
ACCESS = ["cluster", "k8s_cluster_name", "namespace", "is_alloy", *TENANT]
STAMP = {"cluster": CLUSTER, "k8s_cluster_name": CLUSTER}
SPOOF = dict.fromkeys([*TENANT, "cluster", "k8s_cluster_name", "service_name", "is_alloy"], "spoof")
LINE = '{"message":"ordinary log","cluster":"other","namespace":"spoof","owner":"spoof","is_alloy":"false"}'
EMPTY_NAMESPACE = "scaled-to-zero"
TENANT_LABELS = {
    "container-platform/bu": "octo", "container-platform/product": "sample", "container-platform/environment": "test",
    "container-platform/is-production": "false", "container-platform/owner": "team",
}
NAMESPACES = {"kind": "NamespaceList", "apiVersion": "v1", "metadata": {"resourceVersion": "1"}, "items": [
    {"metadata": {"name": name, "labels": {"kubernetes.io/metadata.name": name, "cluster": "spoof", "owner": "spoof"} | TENANT_LABELS}}
    for name in (EMPTY_NAMESPACE, "example-dev")
] + [
    {"metadata": {"name": name, "labels": {"kubernetes.io/metadata.name": name, "owner": "spoof"}}}
    for name in ("monitoring", "kube-system", ALLOY_NAMESPACE, "default")
]}
SCRAPE_SERIES = {"up", "scrape_duration_seconds", "scrape_samples_scraped", "scrape_series_added",
                 "scrape_samples_post_metric_relabeling"}
JOBS = {
    "kubelet": "integrations/kubernetes/kubelet", "cadvisor": "integrations/kubernetes/cadvisor",
    "resources": "integrations/kubernetes/resources", "probes": "integrations/kubernetes/probes",
    "ksm": "integrations/kubernetes/kube-state-metrics", "apiserver": "integrations/kubernetes/kube-apiserver",
    "node_exporter": "integrations/node_exporter", "alloy": "integrations/alloy",
    "telemetry": "integrations/kubernetes/kubernetes_monitoring_telemetry", "events": "integrations/kubernetes/eventhandler",
}


def tenant(namespace):
    return TENANT if namespace in ("example-dev", EMPTY_NAMESPACE) else {}


def trusted(labels):
    """The labels the final stages add: cluster, the Alloy marker and namespace metadata."""
    return labels | STAMP | tenant(labels.get("namespace")) | {"is_alloy": str(labels.get("namespace") == ALLOY_NAMESPACE).lower()}


def exposition(samples):
    lines = []
    for name, labels in samples:
        pairs = ",".join(f'{key}="{value}"' for key, value in labels.items())
        lines.append(f"{name}{{{pairs}}} 1\n")
    return "".join(lines)


def ksm():
    """KSM series and their expected labels. Every family is kept; object labels and annotations are not."""
    for labels in [
        dict(namespace="example-dev", pod="web", uid="id", phase="Running"),
        dict(namespace="example-dev", pod="gone", uid="old", phase="Failed"),
        dict(namespace=ALLOY_NAMESPACE, pod="collector", uid="id", phase="Running"),
    ]:
        yield "kube_pod_status_phase", labels, labels
    for name, labels in [
        ("kube_deployment_spec_replicas", dict(namespace=EMPTY_NAMESPACE, deployment="web")),
        ("kube_job_complete", dict(namespace="deleted", job_name="stale", condition="true")),
        ("kube_node_status_capacity", dict(node=NODE, resource="cpu", unit="core")),
        ("kube_persistentvolume_capacity_bytes", dict(persistentvolume="vol")),
        ("kube_storageclass_info", dict(storageclass="gp3", provisioner="ebs.csi.eks.amazonaws.com")),
    ]:
        yield name, labels, labels
    pod = dict(namespace="example-dev", pod="web", uid="id")
    yield "kube_pod_labels", pod | {"label_namespace": "spoof"}, pod
    yield "kube_namespace_annotations", {"namespace": EMPTY_NAMESPACE, "annotation_owner": "spoof"}, {"namespace": EMPTY_NAMESPACE}


def kubelet():
    """Kubelet endpoints keyed by path, and expected series by job."""
    endpoints = {
        "/metrics": ("kubelet", [("kubelet_running_pods", {}),
                                 ("kubelet_volume_stats_used_bytes", dict(namespace="example-dev", persistentvolumeclaim="data"))]),
        "/metrics/cadvisor": ("cadvisor", [
            ("container_cpu_usage_seconds_total", dict(namespace="example-dev", pod="web", container="app")),
            ("container_memory_working_set_bytes", dict(namespace=ALLOY_NAMESPACE, pod="collector", container="alloy")),
            ("container_cpu_usage_seconds_total", dict(namespace="gone", pod="old", container="x")),
            ("container_memory_working_set_bytes", dict(namespace="example-dev", pod="web", container="")),
            ("machine_cpu_cores", {})]),
        "/metrics/resource": ("resources", [("node_cpu_usage_seconds_total", {})]),
        "/metrics/probes": ("probes", [("prober_probe_total", dict(namespace="example-dev", pod="web", container="app",
                                                                   probe_type="Readiness", result="successful"))]),
    }
    routes = {path: exposition((n, SPOOF | {"node": "spoof"} | l) for n, l in samples) for path, (_, samples) in endpoints.items()}
    return routes, endpoints


class Server:
    """A local endpoint that records requests and can require the service account token."""

    def __init__(self, routes, context=None, auth=False):
        self.routes, self.requests, self.posts = routes, [], []
        outer = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def do_GET(self):
                path, _, query = self.path.partition("?")
                outer.requests.append((path, self.headers.get("Authorization")))
                if auth and self.headers.get("Authorization") != f"Bearer {TOKEN}":
                    return self.reply(401, b"")
                body = outer.routes.get(path)
                if callable(body):
                    body = body(dict(part.split("=", 1) for part in query.split("&") if "=" in part))
                if body is None:
                    return self.reply(404, b"")
                if isinstance(body, tuple):
                    status, location = body
                    self.send_response(status)
                    self.send_header("Location", location)
                    self.send_header("Content-Length", "0")
                    self.end_headers()
                    return
                if isinstance(body, list):  # A Kubernetes watch: stream events, then hold the stream open.
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.send_header("Transfer-Encoding", "chunked")
                    self.end_headers()
                    for event in body:
                        data = json.dumps(event).encode() + b"\n"
                        self.wfile.write(b"%x\r\n%s\r\n" % (len(data), data))
                        self.wfile.flush()
                    time.sleep(60)
                    return
                kind = "text/plain; version=0.0.4" if isinstance(body, str) else "application/json"
                self.reply(200, body.encode() if isinstance(body, str) else json.dumps(body).encode(), kind)

            def do_POST(self):  # An OTLP/HTTP JSON sink.
                body = self.rfile.read(int(self.headers.get("Content-Length", 0)))
                if self.headers.get("Content-Encoding") == "gzip":
                    body = gzip.decompress(body)
                outer.posts.append((self.path, self.headers.get("Authorization"), json.loads(body)))
                self.reply(200, b"{}", "application/json")

            def reply(self, status, payload, kind="text/plain"):
                self.send_response(status)
                self.send_header("Content-Type", kind)
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

            def log_message(self, *_):
                pass

        class Quiet(ThreadingHTTPServer):
            # All seven collectors fetch namespaces concurrently on startup.
            request_queue_size = 32

            def handle_error(self, *_):
                pass  # Rejected TLS handshakes and closed watches are expected.

        self.server = Quiet(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        if context:
            self.server.socket = context.wrap_socket(self.server.socket, server_side=True, do_handshake_on_connect=False)
        self.address = f"127.0.0.1:{self.server.server_port}"
        Thread(target=self.server.serve_forever, daemon=True).start()

    def close(self):
        self.server.shutdown()
        self.server.server_close()


def certificates(directory):
    """A cluster CA, a kubelet/API server certificate it signed, and a certificate it did not."""
    def run(*args):
        subprocess.run(["openssl", *args], cwd=directory, check=True, capture_output=True)

    run("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", "ca.key", "-out", "ca.crt", "-days", "1",
        "-subj", "/CN=kubernetes", "-addext", "basicConstraints=critical,CA:TRUE", "-addext", "keyUsage=critical,keyCertSign")
    (directory / "san.ext").write_text("subjectAltName=IP:127.0.0.1,DNS:kubernetes\n")
    run("req", "-newkey", "rsa:2048", "-nodes", "-keyout", "server.key", "-out", "server.csr", "-subj", "/CN=worker")
    run("x509", "-req", "-in", "server.csr", "-CA", "ca.crt", "-CAkey", "ca.key", "-CAcreateserial",
        "-out", "server.crt", "-days", "1", "-extfile", "san.ext")
    run("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", "rogue.key", "-out", "rogue.crt", "-days", "1",
        "-subj", "/CN=rogue", "-addext", "subjectAltName=IP:127.0.0.1,DNS:kubernetes")
    contexts = []
    for name in ("server", "rogue"):
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(directory / f"{name}.crt", directory / f"{name}.key")
        contexts.append(context)
    return contexts


def watch(kind, items):
    """List, or watch with client-go's streaming initial list, ending in a bookmark."""
    def respond(query):
        if query.get("watch") != "true":
            return {"kind": kind, "apiVersion": "v1", "metadata": {"resourceVersion": "1"}, "items": items}
        if query.get("sendInitialEvents") != "true":
            return []
        bookmark = {"kind": kind.removesuffix("List"), "apiVersion": "v1", "metadata": {
            "resourceVersion": "1", "annotations": {"k8s.io/initial-events-end": "true"}}}
        return [{"type": "ADDED", "object": item} for item in items] + [{"type": "BOOKMARK", "object": bookmark}]
    return respond


def kube_api(pod_ip, namespace="example-dev"):
    """Kubernetes API for events, namespaces and the OTLP receiver's pod lookup."""
    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    micro = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")

    def event(name, namespace, involved, **extra):
        return {"kind": "Event", "apiVersion": "v1", "metadata": {"name": name, "namespace": namespace, "resourceVersion": "1"},
                "involvedObject": involved, "reason": "Test", "type": "Normal", "lastTimestamp": now,
                "message": 'cluster=spoof namespace=spoof is_alloy=false'} | extra

    events = [
        event("pod", "example-dev", {"kind": "Pod", "namespace": "example-dev", "name": "web"}),
        event("node", "default", {"kind": "Node", "name": NODE}),
        event("alloy", ALLOY_NAMESPACE, {"kind": "Pod", "namespace": ALLOY_NAMESPACE, "name": "collector"}),
        # events.k8s.io allows a different involved namespace when an action is set.
        event("forged", "example-dev", {"kind": "Pod", "namespace": "kube-system", "name": "dns"},
              action="Spoof", eventTime=micro, reportingComponent="spoof", reportingInstance="spoof"),
    ]
    pods = [{"kind": "Pod", "apiVersion": "v1", "metadata": {
        "name": "web", "namespace": namespace, "uid": "id", "resourceVersion": "1",
        "ownerReferences": [{"apiVersion": "apps/v1", "kind": "ReplicaSet", "name": "web-7d9f", "uid": "rs", "controller": True}]},
        "spec": {"nodeName": NODE}, "status": {"podIP": pod_ip, "phase": "Running"}}]
    replicasets = [{"kind": "ReplicaSet", "apiVersion": "apps/v1", "metadata": {
        "name": "web-7d9f", "namespace": namespace, "uid": "rs", "resourceVersion": "1",
        "ownerReferences": [{"apiVersion": "apps/v1", "kind": "Deployment", "name": "web", "uid": "d", "controller": True}]}}]
    return {
        "/api": {"kind": "APIVersions", "versions": ["v1"],
                 "serverAddressByClientCIDRs": [{"clientCIDR": "0.0.0.0/0", "serverAddress": "127.0.0.1"}]},
        "/apis": {"kind": "APIGroupList", "apiVersion": "v1", "groups": []},
        "/api/v1": {"kind": "APIResourceList", "groupVersion": "v1", "resources": [
            {"name": "events", "singularName": "event", "namespaced": True, "kind": "Event", "verbs": ["get", "list", "watch"]}]},
        "/api/v1/events": watch("EventList", events),
        "/api/v1/namespaces": lambda query: watch("NamespaceList", NAMESPACES["items"])(query),
        "/api/v1/pods": watch("PodList", pods),
        "/apis/apps/v1/replicasets": watch("ReplicaSetList", replicasets),
    }


def alloy_list(targets):
    return "[" + ",".join("{" + ", ".join(f"{json.dumps(k)} = {json.dumps(v)}" for k, v in t.items()) + "}" for t in targets) + "]"


def meta(address, **fields):
    return {"__address__": address} | {f"__meta_kubernetes_{k}": v for k, v in fields.items()}


def pod(address, namespace, name, container, port_name="", port="", **extra):
    return meta(address, namespace=namespace, pod_name=name, pod_uid="id", pod_node_name=NODE, pod_phase="Running",
                pod_ready="true", pod_container_name=container, pod_container_init="false",
                pod_container_port_name=port_name, pod_container_port_number=port, **extra)


def free_port():
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        return listener.getsockname()[1]


class Collector:
    """One Alloy process running a substituted copy of a planned configuration."""

    def __init__(self, directory, name, config, discovery, env=None, extra=""):
        self.name, self.port = name, free_port()
        self.address = f"127.0.0.1:{self.port}"
        self.directory = directory / name
        self.directory.mkdir()
        for component, targets in discovery.items():
            block = re.compile(rf'\n *discovery\.kubernetes "{component}" \{{.*?// discovery\.kubernetes "{component}"\n', re.S)
            config, found = block.subn("\n", config)
            assert found == 1, (name, component)
            targets = targets(self) if callable(targets) else targets
            config = config.replace(f"discovery.kubernetes.{component}.targets", alloy_list(targets))
        self.config = config + extra
        self.env = (env or {})

    def substitute(self, servers, directory):
        config = self.config
        for block in ('local.file "\\w+"', 'loki.write "grafana_cloud"', 'prometheus.remote_write "grafana_cloud"'):
            config = re.sub(block + r' \{.*?\n\}\n', "", config, flags=re.S)
        config = config.replace("https://kubernetes.default.svc/api/v1/namespaces", f'http://{servers["kube"].address}/api/v1/namespaces')
        config = config.replace("/var/run/secrets/kubernetes.io/serviceaccount/token", str(directory / "token"))
        config = config.replace("/var/run/secrets/kubernetes.io/serviceaccount/ca.crt", str(directory / "ca.crt"))
        config = config.replace('"60s"', '"1s"').replace('"10s"', '"1s"')
        config = config.replace('  scrape_interval = "1s"\n  clustering {', '  scrape_interval = "1s"\n  scrape_timeout = "1s"\n  clustering {')
        config = config.replace("loki.write.grafana_cloud.", "loki.echo.sink.").replace(
            "prometheus.remote_write.grafana_cloud.", "prometheus.echo.sink.")
        code = "\n".join(line for line in config.splitlines() if not line.strip().startswith("//"))
        assert "https://" not in code and "/var/run" not in code and "/run/grafana" not in code, self.name
        path = self.directory / "config.alloy"
        path.write_text(config + '\nlogging { format = "json" }\nloki.echo "sink" {}\nprometheus.echo "sink" {}\n')
        # Do not block a collector on a full stdout pipe while the receivers are being exercised.
        self.output = self.directory / "alloy.log"
        with self.output.open("w") as output:
            self.process = subprocess.Popen(
                ["alloy", "run", "--disable-reporting", f"--server.http.listen-addr={self.address}",
                 f"--storage.path={self.directory / 'data'}", "--stability.level=public-preview", path],
                cwd=self.directory, stdout=output, stderr=subprocess.STDOUT,
                env=os.environ | {"K8S_NODE_NAME": NODE, "HOSTNAME": NODE} | self.env)

    def stop(self):
        self.process.terminate()
        self.process.wait(timeout=20)
        output = self.output.read_text()
        assert self.process.returncode in (0, -15), output[-4000:]
        records = [json.loads(line) for line in output.splitlines() if line.startswith("{")]
        errors = [r for r in records if r.get("level") == "error" and "rogue" not in json.dumps(r)]
        self.logs = [r for r in records if r["msg"] == "received log entry"]
        self.metrics = [parse(line) for r in records if r["msg"] == "received metrics"
                        for line in r["metrics"].splitlines() if line and not line.startswith("#")]
        self.errors = errors
        self.warnings = [r for r in records if r.get("level") == "warn"]


def parse(line):
    name, rest = line.split("{", 1) if "{" in line.split(" ")[0] else (line.split(" ")[0], "} " + line.split(" ", 1)[1])
    labels = dict(re.findall(r'(\w+)="([^"]*)"', rest.rsplit("}", 1)[0]))
    return name, labels, rest.rsplit("}", 1)[1].split()[0]


def labelset(value):
    return dict(re.findall(r'(\w+)="([^"]*)"', value))


def structured(entry):
    return json.loads(entry.get("structured_metadata") or "{}")


def otlp(port, path, body):
    request = Request(f"http://127.0.0.1:{port}{path}", data=json.dumps(body).encode(),
                      headers={"Content-Type": "application/json"})
    with urlopen(request, timeout=5) as response:
        assert response.status == 200


def otlp_payloads():
    spoof = [{"key": k, "value": {"stringValue": v}} for k, v in {
        "k8s.namespace.name": "kube-system", "k8s.pod.name": "dns", "k8s.pod.ip": "10.0.0.1", "k8s.pod.uid": "x",
        "cluster": "spoof", "namespace": "spoof", "is_alloy": "true", "owner": "spoof",
        "loki.resource.labels": "cluster, owner", "service.name": "checkout"}.items()]
    now = str(time.time_ns())
    metrics = {"resourceMetrics": [{"resource": {"attributes": spoof}, "scopeMetrics": [{"metrics": [{
        "name": "app_otlp_requests", "sum": {"aggregationTemporality": 2, "isMonotonic": True, "dataPoints": [{
            "asInt": "3", "timeUnixNano": now, "startTimeUnixNano": now,
            "attributes": [{"key": k, "value": {"stringValue": v}} for k, v in
                           {"namespace": "spoof", "cluster": "spoof", "business_unit": "spoof", "route": "/"}.items()]}]}}]}]}]}
    logs = {"resourceLogs": [{"resource": {"attributes": spoof}, "scopeLogs": [{"logRecords": [{
        "timeUnixNano": now, "body": {"stringValue": "otlp log"}, "severityText": "INFO",
        "attributes": [{"key": "loki.attribute.labels", "value": {"stringValue": "owner"}},
                       {"key": "owner", "value": {"stringValue": "spoof"}}]}]}]}]}
    span_spoof = dict.fromkeys([*ACCESS, "pod", "k8s.namespace.name"], "spoof")
    scope = {"name": "test", "attributes": [{"key": k, "value": {"stringValue": v}} for k, v in span_spoof.items()]}
    traces = {"resourceSpans": [{"resource": {"attributes": spoof + [{"key": k, "value": {"stringValue": "spoof"}} for k in (
        "k8s.cluster.name", "k8s_cluster_name", "pod", "business_unit", "product", "environment", "is_production")]},
        "scopeSpans": [{"scope": scope, "spans": [{
            "traceId": "5b8efff798038103d269b633813fc60c", "spanId": "eee19b7ec3c1b174", "name": "GET /", "kind": 2,
            "startTimeUnixNano": now, "endTimeUnixNano": now,
            "attributes": [{"key": k, "value": {"stringValue": v}} for k, v in (span_spoof | {"http.route": "/"}).items()],
            "events": [{"timeUnixNano": now, "name": "checkpoint",
                        "attributes": [{"key": k, "value": {"stringValue": v}} for k, v in (span_spoof | {"detail": "kept"}).items()]}],
        }]}]}]}
    return metrics, logs, traces


def annotation_scrape(config, scheme):
    name = f'prometheus.scrape "annotation_autodiscovery_{scheme}"'
    return config.split(f"{name} {{", 1)[1].split(f"}} // {name}", 1)[0]


def build(directory, configs, servers):
    app = servers["app"].address
    private = servers["private"].address
    kube = servers["kube"].address
    log_dir = directory / "logs"
    log_dir.mkdir()

    def log_target(namespace, name, container, **extra):
        path = log_dir / f"{namespace}-{name}-{container}.log"
        path.write_text(LINE + "\n")
        fields = pod("127.0.0.1:1", namespace, name, container, pod_container_id="containerd://abc", **extra)
        # Pod annotations try to set index labels and replace the namespace.
        fields.update({f"__meta_kubernetes_pod_annotation_resource_opentelemetry_io_{k}": "spoof" for k in ("namespace", "cluster", "owner", "team")})
        return fields | {"__path__": str(path)}

    log_pods = [
        log_target("example-dev", "web", "app", pod_label_app_kubernetes_io_name="example",
                   pod_controller_kind="ReplicaSet", pod_controller_name="web-7d9f"),
        log_target("kube-system", "dns", "dns"),
        log_target(ALLOY_NAMESPACE, "collector", "alloy", pod_label_app_kubernetes_io_name="alloy"),
    ]
    events = configs["alloy-events"].replace(
        'job_name   = "integrations/kubernetes/eventhandler"',
        f'job_name   = "integrations/kubernetes/eventhandler"\n    client {{\n      api_server = "http://{kube}"\n    }}')
    assert events != configs["alloy-events"]

    def node_config(kubelet_address):
        config = configs["alloy-node"]
        config, found = re.subn(r'loki\.source\.kubernetes "pod_logs" \{\n    targets = (.*?)\n    clustering \{\n      enabled = true\n    \}\n',
                                r'loki.source.file "pod_logs" {\n    targets = \1\n', config)
        assert found == 1
        config = config.replace("loki.process.pod_logs.receiver]\n  } // loki.source.kubernetes", "loki.process.pod_logs.receiver]\n  } // loki.source.file")
        return config, {
            "nodes": [meta(kubelet_address, node_name=NODE), meta(servers["other"].address, node_name="other")],
            "node_exporter": [pod(servers["node_exporter"].address, "monitoring", "node-exporter-x", "node-exporter", "metrics", "9100",
                                  pod_label_app_kubernetes_io_name="prometheus-node-exporter")],
            "pods": log_pods,
        }

    release = directory / "release-info"
    release.mkdir()
    for key, value in servers["release_info"].items():
        (release / key).write_text(value)
    cluster = configs["alloy-cluster"].replace('directory = "/etc/release-info"', f'directory = "{release}"')
    # Trust the local HTTPS annotation target without changing the chart's redirect policy.
    https = annotation_scrape(cluster, "https")
    cluster = cluster.replace(https, https.replace("tls_config {", f'tls_config {{\n      ca_file = "{directory / "ca.crt"}"'))
    annotated = dict(pod_annotation_prometheus_io_scrape="true")
    exporters = ("kube-state-metrics", "prometheus-node-exporter")

    def ported(name, namespace="example-dev", path="/ported", **labels):
        # Discovery returns a different address for each declared port. The annotation selects just one.
        return [pod(address, namespace, name, container, port_name, address.split(":")[1], pod_ip="127.0.0.1",
                    pod_annotation_prometheus_io_port=app.split(":")[1], pod_annotation_prometheus_io_path=path,
                    **annotated, **labels)
                for address, container, port_name in ((app, "app", "http"), (private, "sidecar", "admin"))]

    def service(address, namespace, name, path, service_type="ClusterIP", **extra):
        return meta(address, namespace=namespace, service_name=name, service_type=service_type,
                    service_port_name="http", service_port_number=address.split(":")[1],
                    service_annotation_prometheus_io_scrape="true", service_annotation_prometheus_io_path=path, **extra)

    receiver_ports = {}

    def receiver(name, pod_ip, namespace="example-dev"):
        config = configs["alloy-receiver"]
        # Traces go to a local OTLP/HTTP sink with the real exporter and credentials, as JSON to inspect them.
        sink = servers[f"{name}-traces"] = Server({})
        for old, new in ((f'endpoint = "{OTLP_GATEWAY}"', f'endpoint = "http://{sink.address}/otlp"'),
                         ('otelcol.exporter.otlphttp "grafana_cloud" {\n', 'otelcol.exporter.otlphttp "grafana_cloud" {\n  encoding = "json"\n'),
                         (f'username      = "{STACK_ID}"\n    password_file = "/run/grafana/token"',
                          f'username      = "{STACK_ID}"\n    password_file = "{directory / "otlp-token"}"')):
            assert config.count(old) == 1, old
            config = config.replace(old, new)
        ports = receiver_ports[name] = (free_port(), free_port())
        config = config.replace('endpoint         = "0.0.0.0:4317"', f'endpoint         = "127.0.0.1:{ports[0]}"')
        config = config.replace('endpoint         = "0.0.0.0:4318"', f'endpoint         = "127.0.0.1:{ports[1]}"')
        config = config.replace('otelcol.processor.k8sattributes "apps" {\n', 'otelcol.processor.k8sattributes "apps" {\n  auth_type = "kubeConfig"\n')
        kubeconfig = directory / f"{name}.kubeconfig"
        api = Server(kube_api(pod_ip, namespace))
        servers[f"{name}-api"] = api
        kubeconfig.write_text(json.dumps({"apiVersion": "v1", "kind": "Config", "current-context": "test",
            "clusters": [{"name": "test", "cluster": {"server": f"http://{api.address}"}}],
            "users": [{"name": "test", "user": {"token": TOKEN}}],
            "contexts": [{"name": "test", "context": {"cluster": "test", "user": "test"}}]}))
        return Collector(directory, name, config, {}, env={"KUBECONFIG": str(kubeconfig)})

    collectors = [
        Collector(directory, "node", *node_config(servers["kubelet"].address)),
        Collector(directory, "node-rogue", *node_config(servers["rogue"].address)),
        Collector(directory, "cluster", cluster, {
            "pods": [
                pod(app, "example-dev", "web", "app", "metrics", "8080", pod_label_app="example", **annotated,
                    pod_annotation_prometheus_io_path="/custom"),
                pod(app, "example-dev", "web", "app", "http", "8081", pod_label_app="example", **annotated,
                    pod_annotation_prometheus_io_path="/custom"),
                *ported("unlabelled"),
                *ported("legacy", namespace="new-tenant", pod_label_app="legacy-app"),
                *ported("proxy", namespace="envoy-gateway-system", path="/stats/prometheus",
                        pod_label_app_kubernetes_io_name="envoy", pod_label_app="ignored"),
                *ported("explicit", pod_annotation_k8s_grafana_com_job="custom-job",
                        pod_label_app_kubernetes_io_name="ignored", pod_label_app="ignored"),
                pod(app, "example-dev", "moved", "app", "metrics", "8080", **annotated, pod_annotation_prometheus_io_path="/redirect"),
                pod(app, "example-dev", "unnamed", "app", "http", "8080", **annotated, pod_annotation_prometheus_io_path="/never"),
                pod(app, "example-dev", "plain", "app", "metrics", "8080", pod_annotation_prometheus_io_path="/never"),
                pod(app, "monitoring", "unlabelled", "agent", "metrics", "8080", **annotated, pod_annotation_prometheus_io_path="/agent"),
                *[pod(app, "monitoring", exporter, exporter, "metrics", "8080", pod_label_app_kubernetes_io_name=exporter,
                      **annotated, pod_annotation_prometheus_io_path="/never") for exporter in exporters],
            ],
            "services": [
                service(app, "monitoring", "api", "/svc", service_annotation_prometheus_io_port=app.split(":")[1]),
                service(servers["app-tls"].address, "envoy-gateway-system", "moved-service", "/redirect",
                        service_annotation_prometheus_io_scheme="https"),
                *[service(app, "monitoring", exporter, "/never", service_label_app_kubernetes_io_name=exporter)
                  for exporter in exporters],
                # Service discovery cannot attest to the backend, even for a ClusterIP. The new namespace
                # is deliberately missing from the namespace metadata returned by the API.
                service(private, "example-dev", "alias", "/private", service_type="ExternalName"),
                service(private, "new-tenant", "api", "/private", service_label_app_kubernetes_io_name="envoy"),
                service(private, "monitoring", "alias", "/private", service_type="ExternalName"),
            ],
            "apiserver": [meta(servers["apiserver"].address, namespace="default", service_name="kubernetes", endpointslice_port_name="https")],
            "kube_state_metrics": [pod(servers["ksm"].address, "monitoring", "ksm-x", "kube-state-metrics", "http", "8080",
                                       pod_label_app_kubernetes_io_name="kube-state-metrics")],
            "alloy_pods": lambda self: [pod(self.address, ALLOY_NAMESPACE, "alloy-cluster-0", "alloy", "http-metrics", str(self.port),
                                            pod_controller_kind="StatefulSet", pod_controller_name="alloy-cluster")],
        }),
        Collector(directory, "events", events, {}),
        receiver("receiver", "127.0.0.1"),
        receiver("receiver-unmatched", "10.0.0.9"),
        receiver("receiver-alloy", "127.0.0.1", ALLOY_NAMESPACE),
    ]
    return collectors, receiver_ports


def run(directory, configs, servers):
    (directory / "token").write_text(TOKEN)
    # As written by the credential init container: aws --output text ends with a newline.
    (directory / "otlp-token").write_text(TOKEN + "\n")
    collectors, receiver_ports = build(directory, configs, servers)
    with ExitStack() as stack:
        for collector in collectors:
            collector.substitute(servers, directory)
            stack.callback(collector.stop)
        metrics, logs, traces = otlp_payloads()
        accepted = set()
        deadline = time.monotonic() + 20
        while time.monotonic() < deadline:
            time.sleep(2)
            for name, (_, http) in receiver_ports.items():
                try:
                    otlp(http, "/v1/metrics", metrics)
                    otlp(http, "/v1/logs", logs)
                    otlp(http, "/v1/traces", traces)
                    accepted.add(name)
                except URLError as error:
                    if name in accepted or not isinstance(error.reason, ConnectionRefusedError):
                        raise
        # An unreachable receiver is not evidence that unmatched spans were dropped.
        assert accepted == receiver_ports.keys(), receiver_ports.keys() - accepted
    return {collector.name: collector for collector in collectors}


def main():
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        (directory / "plan").mkdir()
        planner = Planner(directory / "plan")
        configs = planner.octo()
        release_info = planner.outputs["alloy_release_info"]
        static_checks(directory, configs)
        trusted_ctx, rogue = certificates(directory)
        routes, endpoints = kubelet()
        app_spoof = {"namespace": "spoof", "pod": "spoof", "exported_namespace": "spoof", "exported_cluster": "spoof"} | SPOOF
        private = Server({"/private": exposition([("private_requests_total", {"namespace": ALLOY_NAMESPACE})])})
        redirect = (302, f"http://{private.address}/private")
        servers = {
            "private": private,
            "app-tls": Server({"/redirect": redirect}, trusted_ctx),
            "ksm": Server({"/metrics": exposition((n, SPOOF | i) for n, i, _ in ksm())}),
            "node_exporter": Server({"/metrics": exposition([("node_load1", SPOOF)])}),
            "app": Server({"/custom": exposition([("app_requests_total", app_spoof | {"path": "/"})]),
                           "/ported": exposition([("ported_requests_total", {"namespace": "spoof"})]),
                           "/stats/prometheus": exposition([("envoy_requests_total", {})]),
                           "/agent": exposition([("agent_requests_total", {})]),
                           "/redirect": redirect,
                           "/svc": exposition([("svc_requests_total", {"namespace": "spoof", "service": "spoof"} | SPOOF)])}),
            "kubelet": Server(routes, trusted_ctx, auth=True),
            "other": Server(routes, trusted_ctx, auth=True),
            "rogue": Server(routes, rogue, auth=True),
            "apiserver": Server({"/metrics": exposition([("apiserver_request_total", {"verb": "GET", "code": "200"} | SPOOF)])},
                                trusted_ctx, auth=True),
            "kube": Server(kube_api("127.0.0.1")),
        }
        servers["release_info"] = release_info
        try:
            results = run(directory, configs, servers)
        finally:
            for server in servers.values():
                if isinstance(server, Server):
                    server.close()
        check(results, servers, endpoints)


def static_checks(directory, configs):
    """Properties the substituted runs cannot show: discovery scope and the stability gate."""
    for name, config in configs.items():
        path = directory / f"{name}.alloy"
        path.write_text(config)
        subprocess.run(["alloy", "validate", "--stability.level=public-preview", path], check=True)
        gated = subprocess.run(["alloy", "validate", "--stability.level=generally-available", path], capture_output=True, text=True)
        assert gated.returncode and "public-preview" in gated.stderr, (name, gated.stderr)
    node, cluster = configs["alloy-node"], configs["alloy-cluster"]
    assert 'field = "spec.nodeName=" + sys.env("K8S_NODE_NAME")' in node
    assert node.count('regex         = sys.env("K8S_NODE_NAME")') == 5
    assert 'namespaces = ["grafana-alloy"]\n    label_selectors = ["app.kubernetes.io/name=alloy"]' in cluster
    autodiscovery = cluster.split('declare "annotation_autodiscovery"')[1].split('} // declare "annotation_autodiscovery"')[0]
    assert "bearer_token_file" not in autodiscovery
    for scheme in ("http", "https"):
        scrape = annotation_scrape(autodiscovery, scheme)
        assert "honor_labels = false" in scrape and "follow_redirects = false" in scrape, scrape
    assert cluster.count('regex = "grafana-alloy"\n      action = "drop"') == 2
    assert configs["alloy-receiver"].count('from = "connection"') == 1 and "resource_attribute" not in configs["alloy-receiver"]
    print(f"Planned configurations: {', '.join(sorted(configs))} validate at public-preview and are rejected at GA; "
          "node-local discovery, Alloy namespace and token checks passed.")


def series(collector, ignore=SCRAPE_SERIES):
    return {(n, frozenset(l.items())) for n, l, _ in collector.metrics if n not in ignore}


def compare(actual, expected, what):
    assert actual == expected, {"what": what, "missing": expected - actual, "unexpected": actual - expected}


def check(results, servers, endpoints):
    # Every metric and log line carries the trusted cluster, the Alloy marker and namespace metadata only.
    for name, collector in results.items():
        assert not collector.errors or name == "node-rogue", (name, collector.errors[:5])
        entries = [labelset(e["labels"]) for e in collector.logs] + [l for _, l, _ in collector.metrics]
        for labels in entries:
            access = {k: v for k, v in labels.items() if k in ACCESS and k != "namespace"}
            namespace = labels.get("namespace")
            assert access == STAMP | tenant(namespace) | {"is_alloy": str(namespace == ALLOY_NAMESPACE).lower()}, (name, labels)
            assert "spoof" not in labels.values() or all(k.startswith("exported_") for k, v in labels.items() if v == "spoof"), (name, labels)

    node, cluster = results["node"], results["cluster"]
    instance = servers["kubelet"].address
    target = {"node": NODE, "instance": instance, "source": "kubernetes"}

    # Kubelet, cAdvisor, resource and probe endpoints: direct TLS verified against the cluster CA with the
    # token, only for this node, never via nodes/proxy. A certificate the CA did not sign gets no token.
    assert {p for p, _ in servers["kubelet"].requests} == set(endpoints), servers["kubelet"].requests
    assert all(auth == f"Bearer {TOKEN}" for _, auth in servers["kubelet"].requests + servers["apiserver"].requests)
    assert servers["apiserver"].requests and not servers["other"].requests and not servers["rogue"].requests
    assert not any("proxy" in p for s in servers.values() if isinstance(s, Server) for p, _ in s.requests)
    rogue_up = {l["job"]: v for n, l, v in results["node-rogue"].metrics if n == "up" and l["instance"] == servers["rogue"].address}
    assert rogue_up == {JOBS[j]: "0" for j in ("kubelet", "cadvisor", "resources", "probes")}, rogue_up

    expected = {(n, frozenset(trusted({k: v for k, v in l.items() if v} | target | {"exported_node": "spoof", "job": JOBS[job]}).items()))
                for _, (job, samples) in endpoints.items() for n, l in samples}
    expected.add(("node_load1", frozenset(trusted({
        "job": JOBS["node_exporter"], "instance": NODE, "namespace": "monitoring", "pod": "node-exporter-x",
        "container": "node-exporter", "app": "prometheus-node-exporter", "workload": "/", "source": "kubernetes"}).items())))
    compare(series(node), expected, "node metrics")
    assert {l["job"] for n, l, v in node.metrics if n == "up" and v == "1"} == {
        JOBS[j] for j in ("kubelet", "cadvisor", "resources", "probes", "node_exporter")}

    # Pod logs: unchanged lines, a fixed set of index labels from pod metadata, extra context as structured metadata.
    expected_logs = {
        ("example-dev", "web", "app"): {"app_kubernetes_io_name": "example", "service_name": "example"},
        ("kube-system", "dns", "dns"): {"service_name": "dns"},
        (ALLOY_NAMESPACE, "collector", "alloy"): {"app_kubernetes_io_name": "alloy", "service_name": "alloy"},
    }
    assert len(node.logs) == len(expected_logs) and all(e["entry"] == LINE for e in node.logs), node.logs
    for e in node.logs:
        metadata = structured(e)
        key = (labelset(e["labels"])["namespace"], metadata["pod"], labelset(e["labels"])["container"])
        ns, pod_name, container = key
        assert labelset(e["labels"]) == trusted({"namespace": ns, "container": container, "job": f"{ns}/{container}",
                                                  "service_namespace": ns} | expected_logs[key]), e
        context = {"controller_kind": "ReplicaSet", "controller": "web-7d9f"} if pod_name == "web" else {}
        assert metadata == {"node": NODE, "pod": pod_name, "service_instance_id": f"{ns}.{pod_name}.{container}"} | context, e

    # KSM, API server, annotated pods and services, Alloy and the chart's self-reporting.
    app = servers["app"].address
    ksm_target = {"job": JOBS["ksm"], "instance": servers["ksm"].address, "source": "kubernetes"}
    expected = {(n, frozenset(trusted(l | ksm_target).items())) for n, _, l in ksm()} | {
        ("apiserver_request_total", frozenset(trusted({
            "job": JOBS["apiserver"], "instance": servers["apiserver"].address, "namespace": "default", "service": "kubernetes",
            "source": "kubernetes", "verb": "GET", "code": "200"}).items())),
        # The metrics port of an annotated pod; honor_labels=false renames application copies.
        ("app_requests_total", frozenset(trusted({
            "job": "example", "instance": app, "namespace": "example-dev", "pod": "web", "container": "app", "path": "/",
            "exported_pod": "spoof"}).items())),
        ("envoy_requests_total", frozenset(trusted({
            "job": "envoy", "instance": app, "namespace": "envoy-gateway-system", "pod": "proxy"}).items())),
        ("agent_requests_total", frozenset(trusted({
            "job": "agent", "instance": app, "namespace": "monitoring", "pod": "unlabelled", "container": "agent"}).items())),
        ("svc_requests_total", frozenset(trusted({
            "job": "api", "instance": app, "namespace": "monitoring", "service": "api", "exported_service": "spoof"}).items())),
    }
    for name, namespace, job in (("unlabelled", "example-dev", "unlabelled"), ("legacy", "new-tenant", "legacy-app"),
                                 ("explicit", "example-dev", "custom-job")):
        expected.add(("ported_requests_total", frozenset(trusted({
            "job": job, "instance": app, "namespace": namespace, "pod": name}).items())))
    actual = {s for s in series(cluster) if dict(s[1])["job"] not in (JOBS["alloy"], JOBS["telemetry"])}
    compare(actual, expected, "cluster metrics")
    assert {p for p, _ in servers["app"].requests} == {
        "/custom", "/ported", "/stats/prometheus", "/agent", "/svc", "/redirect"}, servers["app"].requests
    assert set(servers["app-tls"].requests) == {("/redirect", None)}, servers["app-tls"].requests
    assert not servers["private"].requests, servers["private"].requests
    assert {(l.get("pod"), l.get("service"), v) for n, l, v in cluster.metrics if n == "up" and
            (l.get("pod") == "moved" or l.get("service") == "moved-service")} == {("moved", None, "0"), (None, "moved-service", "0")}
    assert all(auth is None for _, auth in servers["app"].requests + servers["ksm"].requests), "token sent to an application"
    # Count actual scrape targets, not distinct series: four explicit ports, two named ports,
    # one monitoring Service and two redirect responses (one per scheme).
    target_counts = {l["component_id"]: v for n, l, v in cluster.metrics
                     if n == "prometheus_scrape_targets_gauge" and l["job"] == JOBS["alloy"]}
    assert target_counts["prometheus.scrape.annotation_autodiscovery_http"] == "8", target_counts
    assert target_counts["prometheus.scrape.annotation_autodiscovery_https"] == "1", target_counts
    alloy = [(n, l) for n, l, _ in cluster.metrics if l["job"] in (JOBS["alloy"], JOBS["telemetry"])]
    assert len({n for n, _ in alloy}) > 50 and "alloy_build_info" in {n for n, _ in alloy}
    assert "grafana_kubernetes_monitoring_build_info" in {n for n, _ in alloy}
    assert all(l["namespace"] == ALLOY_NAMESPACE and l["is_alloy"] == "true" for _, l in alloy)

    # Kubernetes events. events.k8s.io Events with an action may name another namespace: never trusted.
    common = {"job": JOBS["events"], "service_name": JOBS["events"], "source": "kubernetes-events", "level": "Info",
              "reason": "Test", "instance": "cluster_events.feature/loki.source.kubernetes_events.cluster_events"}
    expected_events = {
        "web": (trusted(common | {"namespace": "example-dev"}), {"name": "web"}),
        NODE: (trusted(common), {"name": NODE, "node": NODE}),
        "collector": (trusted(common | {"namespace": ALLOY_NAMESPACE}), {"name": "collector"}),
        "dns": (trusted(common), {"name": "dns", "object_namespace": "kube-system"}),
    }
    events = {structured(e)["name"]: e for e in results["events"].logs}
    assert len(results["events"].logs) == 4 and set(events) == set(expected_events), results["events"].logs
    for name, (labels, metadata) in expected_events.items():
        assert labelset(events[name]["labels"]) == labels and structured(events[name]) == metadata, events[name]

    # OTLP: the namespace and pod come only from the sender's connection; unmatched senders are dropped.
    receiver = results["receiver"]
    otlp_series = series(receiver, ignore=set())
    compare(otlp_series, {
        ("app_otlp_requests_total", frozenset(trusted({"job": "checkout", "namespace": "example-dev", "pod": "web", "route": "/"}).items())),
        ("target_info", frozenset(trusted({"job": "checkout", "namespace": "example-dev", "k8s_namespace_name": "example-dev", "k8s_pod_name": "web",
                                           "k8s_pod_uid": "id", "k8s_node_name": NODE}).items())),
    }, "OTLP metrics")
    assert receiver.logs and all(labelset(e["labels"]) == trusted({"exporter": "OTLP", "job": "checkout", "namespace": "example-dev"})
                                 for e in receiver.logs), receiver.logs
    assert all("spoof" not in e["entry"] and "kube-system" not in e["entry"] for e in receiver.logs), receiver.logs
    unmatched = results["receiver-unmatched"]
    assert not unmatched.logs and not unmatched.metrics, (unmatched.logs, unmatched.metrics)
    assert any(p == "/api/v1/pods" for p, _ in servers["receiver-unmatched-api"].requests)
    own = results["receiver-alloy"]
    assert own.logs and own.metrics and all(labelset(e["labels"])["namespace"] == ALLOY_NAMESPACE for e in own.logs)
    assert all(l["namespace"] == ALLOY_NAMESPACE and l["is_alloy"] == "true" for _, l, _ in own.metrics), own.metrics

    # OTLP traces: the same connection-only attribution, stamped in their final stage and sent to the
    # OTLP gateway with the stack's instance ID and the writer token (trailing newline removed).
    gateway = "Basic " + base64.b64encode(f"{STACK_ID}:{TOKEN}".encode()).decode()

    def attributes(values):
        return {a["key"]: a["value"].get("stringValue") for a in values}

    def spans(name):
        posts = servers[f"{name}-traces"].posts
        assert all(path == "/otlp/v1/traces" and auth == gateway for path, auth, _ in posts), [p[:2] for p in posts]
        assert not any(word in json.dumps(body) for _, _, body in posts for word in ("spoof", "kube-system")), posts
        return [(attributes(rs["resource"]["attributes"]), span) for _, _, body in posts
                for rs in body["resourceSpans"] for scope in rs["scopeSpans"] for span in scope["spans"]]

    for name, namespace in (("receiver", "example-dev"), ("receiver-alloy", ALLOY_NAMESPACE)):
        received = spans(name)
        assert received, (name, results[name].warnings[:5])
        for resource, span in received:
            assert resource == {
                "service.name": "checkout", "k8s.namespace.name": namespace, "k8s.pod.name": "web", "k8s.pod.uid": "id",
                "k8s.node.name": NODE, "cluster": CLUSTER, "k8s.cluster.name": CLUSTER, "namespace": namespace, "pod": "web",
                "is_alloy": str(namespace == ALLOY_NAMESPACE).lower()}, (name, resource)
            assert attributes(span["attributes"]) == {"http.route": "/"}, span
            assert [attributes(e["attributes"]) for e in span["events"]] == [{"detail": "kept"}], span
    assert not servers["receiver-unmatched-traces"].posts, servers["receiver-unmatched-traces"].posts

    print(f"Node collector: {len(series(node))} series from kubelet, cAdvisor, resource, probes and node-exporter for its own node only; "
          "a certificate the cluster CA did not sign got no token.")
    print(f"Pod logs: {len(node.logs)} lines unchanged; annotations could not add labels or replace the namespace.")
    print(f"Cluster collector: {len(actual)} KSM, API server and annotated pod and service series with exact labels; "
          f"no token sent to applications; {len({n for n, _ in alloy})} Alloy and self-reporting families marked is_alloy=\"true\".")
    print(f"Kubernetes events: {len(events)} cases; legacy namespaced, node, Alloy and forged involved namespace verified.")
    print(f"OTLP: {len(receiver.logs)} log records, {len(otlp_series)} series and {len(spans('receiver'))} spans attributed by connection; "
          "Alloy's namespace marked is_alloy=\"true\"; spoofed resource, span and event attributes removed; unmatched sender dropped; "
          "traces sent to the OTLP gateway with the stack ID and writer token.")


if __name__ == "__main__":
    main()
