"""Exercise the OCTO collector with real Alloy, local inputs and echo receivers only."""

from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
from pathlib import Path
import re
import socket
import ssl
import subprocess
import tempfile
from threading import Thread
import time
from urllib.parse import parse_qs, urlparse


TEMPLATE = Path(__file__).resolve().parents[1] / "templates/grafana-alloy.alloy.tftpl"
CLUSTER = "container-platform-octo-nonlive"
ALLOY_NAMESPACE = "grafana-alloy"
TOKEN = "synthetic-service-account-token"
NODE = "worker"
PODS = {
    "example-dev": ("web", ["app", "sidecar"]),
    "kube-system": ("dns", ["dns"]),
    "monitoring": ("exporter", ["node-exporter"]),
    ALLOY_NAMESPACE: ("collector", ["load-credential", "alloy"]),
}
SERVICE_NAMES = {"example-dev": "example", "monitoring": "prometheus-node-exporter"}
TENANT = dict(business_unit="octo", product="sample", environment="test", is_production="false", owner="team")
ACCESS = ["cluster", "namespace", "is_alloy", *TENANT, "service_name"]
LINE = '{"message":"ordinary log","cluster":"other","namespace":"spoof","owner":"spoof","is_alloy":"false"}'
EMPTY_NAMESPACE = "scaled-to-zero"
TENANT_LABELS = {
    "container-platform/bu": "octo", "container-platform/product": "sample", "container-platform/environment": "test",
    "container-platform/is-production": "false", "container-platform/owner": "team",
}
NAMESPACES = {"items": [
    {"metadata": {"labels": {"kubernetes.io/metadata.name": name, "cluster": "spoof", "owner": "spoof"} | TENANT_LABELS}}
    for name in (EMPTY_NAMESPACE, "example-dev")
] + [
    {"metadata": {"labels": {"kubernetes.io/metadata.name": name, "owner": "spoof"}}}
    for name in ("monitoring", "kube-system", ALLOY_NAMESPACE, "default")
]}
SPOOF = dict.fromkeys([*TENANT, "cluster", "service_name", "is_alloy"], "spoof")
# Every scrape also yields these per-target series. They are checked through `up`.
SCRAPE_SERIES = {"up", "scrape_duration_seconds", "scrape_samples_scraped", "scrape_series_added",
                 "scrape_samples_post_metric_relabeling"}


def tenant(namespace):
    return TENANT if namespace in ("example-dev", EMPTY_NAMESPACE) else {}


def ksm():
    """Yield KSM name, object labels and expected labels. Every family is kept."""
    job = {"job": "kube-state-metrics"}
    for ns, (pod, _) in PODS.items():
        identity = dict(namespace=ns, pod=pod, uid="id", phase="Running")
        yield "kube_pod_status_phase", identity, identity | job | tenant(ns) | {"service_name": SERVICE_NAMES.get(ns, pod)}
    gone = dict(namespace="example-dev", pod="gone", uid="old", phase="Failed")
    yield "kube_pod_status_phase", gone, gone | job | TENANT
    container = dict(namespace="example-dev", pod="web", uid="id", container="app", reason="Error")
    yield "kube_pod_container_status_terminated_reason", container, container | job | TENANT | {"service_name": "example"}
    for labels, extra in [
        (dict(namespace=EMPTY_NAMESPACE, deployment="web"), TENANT),
        (dict(namespace="deleted", job_name="stale", condition="true"), {}),
        (dict(node=NODE, resource="cpu", unit="core"), {}),
        (dict(persistentvolume="vol"), {}),
        (dict(storageclass="gp3", provisioner="ebs.csi.eks.amazonaws.com"), {}),
    ]:
        name = {"deployment": "kube_deployment_spec_replicas", "job_name": "kube_job_complete",
                "node": "kube_node_status_capacity", "persistentvolume": "kube_persistentvolume_capacity_bytes",
                "storageclass": "kube_storageclass_info"}[next(k for k in labels if k != "namespace")]
        yield name, labels, labels | job | extra
    # Workload-controlled object labels and annotations never reach Mimir.
    pod = dict(namespace="example-dev", pod="web", uid="id")
    yield "kube_pod_labels", pod | {"label_namespace": "spoof"}, pod | job | TENANT | {"service_name": "example"}
    yield "kube_namespace_annotations", {"namespace": EMPTY_NAMESPACE, "annotation_owner": "spoof"}, {"namespace": EMPTY_NAMESPACE} | job | TENANT


def exposition(samples):
    lines = []
    for name, labels in samples:
        pairs = ",".join(f'{key}="{value}"' for key, value in labels.items())
        lines.append(f"{name}{{{pairs}}} 1\n")
    return "".join(lines)


def kubelet(node):
    """Kubelet, cAdvisor, resource and probe endpoints on one TLS port, keyed by path."""
    target = {"node": NODE, "instance": NODE}
    pods = [
        ("container_cpu_usage_seconds_total", dict(namespace="example-dev", pod="web", container="app"),
         TENANT | {"service_name": "example"}),
        ("container_memory_working_set_bytes", dict(namespace=ALLOY_NAMESPACE, pod="collector", container="alloy"),
         {"service_name": "collector"}),
        ("container_cpu_usage_seconds_total", dict(namespace="gone", pod="old", container="x"), {}),
        ("machine_cpu_cores", {}, {}),
    ]
    endpoints = {
        "/metrics": [
            ("kubelet_running_pods", {}, {}),
            ("kubelet_volume_stats_used_bytes", dict(namespace="example-dev", persistentvolumeclaim="data"), TENANT),
            ("kubelet_node_name", {"node": "spoof"}, {"exported_node": "spoof"}),
        ],
        "/metrics/cadvisor": pods,
        "/metrics/resource": [("node_cpu_usage_seconds_total", {}, {})],
        "/metrics/probes": [("prober_probe_total", dict(namespace="example-dev", pod="web", container="app",
                                                       probe_type="Readiness", result="successful"),
                             TENANT | {"service_name": "example"})],
    }
    jobs = {"/metrics": "kubelet", "/metrics/cadvisor": "cadvisor", "/metrics/resource": "kubelet-resource",
            "/metrics/probes": "kubelet-probes"}
    routes = {path: exposition((n, SPOOF | l) for n, l, _ in samples)
              for path, samples in endpoints.items()}
    expected = {(n, frozenset(({k: v for k, v in l.items() if k != "node"} | extra | target | {"job": jobs[path]}).items()))
                for path, samples in endpoints.items() for n, l, extra in samples}
    return routes, expected


class Server:
    """A local endpoint that records requests. TLS servers require the service account token."""

    def __init__(self, routes, context=None, auth=False):
        self.routes, self.requests = routes, []
        outer = self

        class Handler(BaseHTTPRequestHandler):
            def do_GET(self):
                url = urlparse(self.path)
                outer.requests.append((url.path, self.headers.get("Authorization")))
                if auth and self.headers.get("Authorization") != f"Bearer {TOKEN}":
                    self.send_response(401)
                    self.end_headers()
                    return
                body = outer.routes.get(url.path)
                if callable(body):
                    body = body(parse_qs(url.query))
                if body is None:
                    self.send_response(404)
                    self.end_headers()
                    return
                if isinstance(body, list):  # A Kubernetes watch: stream events, then hold the stream open.
                    self.send_response(200)
                    self.send_header("Content-Type", "application/json")
                    self.end_headers()
                    for event in body:
                        self.wfile.write(json.dumps(event).encode() + b"\n")
                        self.wfile.flush()
                    time.sleep(30)
                    return
                kind = "text/plain; version=0.0.4" if isinstance(body, str) else "application/json"
                payload = body.encode() if isinstance(body, str) else json.dumps(body).encode()
                self.send_response(200)
                self.send_header("Content-Type", kind)
                self.send_header("Content-Length", str(len(payload)))
                self.end_headers()
                self.wfile.write(payload)

            def log_message(self, *_):
                pass

        class Quiet(ThreadingHTTPServer):
            def handle_error(self, *_):
                pass  # Rejected TLS handshakes are expected.

        self.server = Quiet(("127.0.0.1", 0), Handler)
        self.server.daemon_threads = True
        if context:
            self.server.socket = context.wrap_socket(self.server.socket, server_side=True, do_handshake_on_connect=False)
        self.address = f"127.0.0.1:{self.server.server_port}"
        self.thread = Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def close(self):
        self.server.shutdown()
        self.server.server_close()


def certificates(directory):
    """A cluster CA, a kubelet/API server certificate it signed, and a certificate it did not."""
    def run(*args):
        subprocess.run(["openssl", *args], cwd=directory, check=True, capture_output=True)

    run("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", "ca.key", "-out", "ca.crt", "-days", "1",
        "-subj", "/CN=kubernetes", "-addext", "basicConstraints=critical,CA:TRUE", "-addext", "keyUsage=critical,keyCertSign")
    (directory / "san.ext").write_text("subjectAltName=IP:127.0.0.1,DNS:kubernetes.default.svc\n")
    run("req", "-newkey", "rsa:2048", "-nodes", "-keyout", "server.key", "-out", "server.csr", "-subj", "/CN=worker")
    run("x509", "-req", "-in", "server.csr", "-CA", "ca.crt", "-CAkey", "ca.key", "-CAcreateserial",
        "-out", "server.crt", "-days", "1", "-extfile", "san.ext")
    run("req", "-x509", "-newkey", "rsa:2048", "-nodes", "-keyout", "rogue.key", "-out", "rogue.crt", "-days", "1",
        "-subj", "/CN=rogue", "-addext", "subjectAltName=IP:127.0.0.1,DNS:kubernetes.default.svc")
    contexts = []
    for name in ("server", "rogue"):
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(directory / f"{name}.crt", directory / f"{name}.key")
        contexts.append(context)
    return contexts


def watch(query, items):
    """List, or watch with client-go's streaming initial list, ending in a bookmark."""
    if query.get("watch") != ["true"]:
        return {"kind": "EventList", "apiVersion": "v1", "metadata": {"resourceVersion": "1"}, "items": items}
    if query.get("sendInitialEvents") != ["true"]:
        return []
    bookmark = {"kind": "Event", "apiVersion": "v1", "metadata": {
        "resourceVersion": "1", "annotations": {"k8s.io/initial-events-end": "true"}}}
    return [{"type": "ADDED", "object": item} for item in items] + [{"type": "BOOKMARK", "object": bookmark}]


def events():
    now = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    micro = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.%fZ")

    def event(name, namespace, involved, **extra):
        return {"metadata": {"name": name, "namespace": namespace, "resourceVersion": "1"},
                "involvedObject": involved, "reason": "Test", "type": "Normal", "lastTimestamp": now,
                "message": '{"namespace":"spoof","cluster":"spoof","is_alloy":"false"}'} | extra

    items = [
        event("pod", "example-dev", {"kind": "Pod", "namespace": "example-dev", "name": "web"}),
        event("node", "default", {"kind": "Node", "name": NODE}),
        event("alloy", ALLOY_NAMESPACE, {"kind": "Pod", "namespace": ALLOY_NAMESPACE, "name": "collector"}),
        # events.k8s.io allows a different involved namespace when an action is set.
        event("forged", "example-dev", {"kind": "Pod", "namespace": "kube-system", "name": "dns"},
              action="Spoof", eventTime=micro, reportingComponent="spoof", reportingInstance="spoof"),
    ]
    common = {"cluster": CLUSTER, "job": "kubernetes-events", "service_name": "kubernetes-events"}
    expected = {
        "pod": (common | {"namespace": "example-dev", "is_alloy": "false"} | TENANT, {}),
        "node": (common | {"is_alloy": "false"}, {}),
        "alloy": (common | {"namespace": ALLOY_NAMESPACE, "is_alloy": "true"}, {}),
        "forged": (common | {"is_alloy": "false"}, {"object_namespace": "kube-system"}),
    }
    resources = {"kind": "APIResourceList", "groupVersion": "v1", "resources": [
        {"name": "events", "singularName": "event", "namespaced": True, "kind": "Event", "verbs": ["get", "list", "watch"]},
    ]}
    routes = {
        "/api": {"kind": "APIVersions", "versions": ["v1"],
                 "serverAddressByClientCIDRs": [{"clientCIDR": "0.0.0.0/0", "serverAddress": "127.0.0.1"}]},
        "/apis": {"kind": "APIGroupList", "apiVersion": "v1", "groups": []},
        "/api/v1": resources,
        "/api/v1/events": lambda query: watch(query, [item | {"kind": "Event", "apiVersion": "v1"} for item in items]),
        "/api/v1/namespaces": NAMESPACES,
    }
    return routes, expected


def target(directory, namespace, pod, container, app):
    path = directory / f"{namespace}-{pod}-{container}.log"
    path.write_text(LINE + "\n")
    metadata = {
        "namespace": namespace, "pod_name": pod, "pod_uid": "id", "pod_node_name": NODE, "pod_phase": "Running",
        "pod_container_name": container, "pod_container_init": "false",
        "pod_label_container_platform_owner": "spoof", "pod_label_is_alloy": "false", "pod_label_namespace": "spoof",
    }
    # Exporters and Alloy are annotated too, but only their dedicated jobs scrape them.
    if namespace in ("example-dev", "monitoring", ALLOY_NAMESPACE):
        metadata["pod_annotation_prometheus_io_scrape"] = "true"
    address = "127.0.0.1:9000"
    if namespace == "example-dev":
        metadata.update(pod_label_app="example", pod_controller_kind="ReplicaSet", pod_controller_name="web-rs",
                        pod_annotation_prometheus_io_port=app.split(":")[1], pod_annotation_prometheus_io_path="/custom",
                        **{f"namespace_label_container_platform_{k}": v for k, v in
                           dict(bu="octo", product="sample", environment="test", is_production="false", owner="team").items()})
    if namespace == "monitoring":
        metadata.update(pod_label_app_kubernetes_io_name="prometheus-node-exporter", pod_container_port_number="9100")
        address = app.replace(app.split(":")[1], str(app_ports["node_exporter"]))
    fields = {f"__meta_kubernetes_{k}": v for k, v in metadata.items()}
    fields.update(__address__=address, __path__=str(path), cluster="spoof", owner="spoof", namespace="spoof", is_alloy="spoof")
    return fields


app_ports = {}


def endpointslices(app, apiserver):
    def slice(namespace, service, address, **meta):
        fields = {"__address__": address, "__meta_kubernetes_namespace": namespace,
                  "__meta_kubernetes_service_name": service, "__meta_kubernetes_endpointslice_endpoint_conditions_ready": "true"}
        return fields | {f"__meta_kubernetes_{k}": v for k, v in meta.items()}

    annotated = dict(service_annotation_prometheus_io_scrape="true", service_annotation_prometheus_io_port=app.split(":")[1],
                     service_annotation_prometheus_io_path="/svc")
    return [
        slice("example-dev", "api", "127.0.0.1:8080", pod_name="api-0", **annotated),
        slice("example-dev", "web", "127.0.0.1:8080", pod_name="web", pod_annotation_prometheus_io_scrape="true", **annotated),
        slice("example-dev", "terminating", "127.0.0.1:8080", endpointslice_endpoint_conditions_ready="false", **annotated),
        slice("monitoring", "kube-state-metrics", "127.0.0.1:8080", service_label_app_kubernetes_io_name="kube-state-metrics", **annotated),
        slice(ALLOY_NAMESPACE, "alloy", "127.0.0.1:8080", **annotated),
        slice("default", "kubernetes", apiserver, endpointslice_port_name="https"),
    ]


def alloy_list(targets):
    return "[" + ",".join("{" + ", ".join(f"{json.dumps(k)} = {json.dumps(v)}" for k, v in t.items()) + "}" for t in targets) + "]"


def render(directory, logs, metrics):
    inputs = {"cluster": CLUSTER, "alloy_namespace": ALLOY_NAMESPACE, "metrics": metrics, "logs": logs}
    expression = f'jsonencode(templatefile("{TEMPLATE}", jsondecode({json.dumps(json.dumps(inputs))})))'
    result = subprocess.check_output(["terraform", "console"], input=expression + "\n", cwd=directory, text=True)
    config = json.loads(json.loads(result))
    path = directory / "test.alloy"
    path.write_text(config)
    # Both signals use public-preview enrichment. Check the gate rejects them at GA.
    subprocess.run(["alloy", "validate", "--stability.level=public-preview", path], check=True)
    gated = subprocess.run(["alloy", "validate", "--stability.level=generally-available", path], capture_output=True, text=True)
    assert gated.returncode and "public-preview" in gated.stderr, gated.stderr
    assert ('loki.source.kubernetes "' in config) == logs
    assert ('loki.source.kubernetes_events "' in config) == logs
    assert config.count('prometheus.scrape "') == 10 * metrics
    assert "https://kubernetes.default.svc/api/v1/namespaces" in config
    assert "insecure_skip_verify" not in config and "/api/v1/nodes" not in config
    return config


def run(directory, servers):
    render(directory, logs=True, metrics=False)
    render(directory, logs=False, metrics=True)
    config = render(directory, logs=True, metrics=True)
    path = directory / "test.alloy"
    (directory / "token").write_text(TOKEN)

    # Substitute only discovery, the log reader, credentials and endpoints. Keep the actual pipeline rules.
    pods = [target(directory, ns, pod, c, servers["app"].address) for ns, (pod, containers) in PODS.items() for c in containers]
    pods.append(target(directory, "", "missing-namespace", "app", servers["app"].address))
    nodes = [{"__address__": servers["kubelet"].address, "__meta_kubernetes_node_name": NODE},
             {"__address__": servers["rogue"].address, "__meta_kubernetes_node_name": "rogue"}]
    config = re.sub(r'discovery\.kubernetes "\w+" \{.*?\n\}\n', "", config, flags=re.S)
    for block in ('local.file "\\w+"', 'loki.write "production"', 'prometheus.remote_write "production"'):
        config = re.sub(block + r' \{.*?\n\}\n', "", config, flags=re.S)
    config = config.replace("discovery.kubernetes.pods.targets", alloy_list(pods))
    config = config.replace("discovery.kubernetes.nodes.targets", alloy_list(nodes))
    config = config.replace("discovery.kubernetes.endpointslices.targets",
                            alloy_list(endpointslices(servers["app"].address, servers["apiserver"].address)))
    config = config.replace('loki.source.kubernetes "', 'loki.source.file "')
    config = config.replace('job_name   = "kubernetes-events"',
                            f'job_name   = "kubernetes-events"\n  client {{\n    api_server = "http://{servers["kube"].address}"\n  }}')
    config = config.replace("kube-state-metrics.monitoring.svc:8080", servers["ksm"].address)
    config = config.replace("https://kubernetes.default.svc/api/v1/namespaces", f'http://{servers["kube"].address}/api/v1/namespaces')
    config = config.replace("/var/run/secrets/kubernetes.io/serviceaccount/token", str(directory / "token"))
    config = config.replace("/var/run/secrets/kubernetes.io/serviceaccount/ca.crt", str(directory / "ca.crt"))
    config, scrapes = re.subn(r'scrape_interval( *)= "60s"', r'scrape_interval\1= "1s"\n  scrape_timeout\1 = "1s"', config)
    assert scrapes == 10, scrapes
    config = config.replace("loki.write.", "loki.echo.").replace("prometheus.remote_write.", "prometheus.echo.")
    assert "https://" not in config and "kubernetes.default.svc:" not in config and "/var/run" not in config
    path.write_text(config + '\nlogging { format = "json" }\nloki.echo "production" {}\nprometheus.echo "production" {}\n')
    with socket.socket() as listener:
        listener.bind(("127.0.0.1", 0))
        address = f"127.0.0.1:{listener.getsockname()[1]}"
    with subprocess.Popen(["alloy", "run", "--disable-reporting", f"--server.http.listen-addr={address}",
                           f"--storage.path={directory / 'data'}", "--stability.level=public-preview", path],
                          cwd=directory, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True) as process:
        try:
            # The Prometheus scrape manager reloads targets on a five-second interval.
            output, _ = process.communicate(timeout=20)
        except subprocess.TimeoutExpired:
            process.terminate()
            output, _ = process.communicate(timeout=10)
    assert process.returncode == 0, output
    return [json.loads(line) for line in output.splitlines() if line.startswith("{")]


def parse(line):
    name, rest = line.split("{", 1) if "{" in line.split(" ")[0] else (line.split(" ")[0], "} " + line.split(" ", 1)[1])
    labels = dict(re.findall(r'(\w+)="([^"]*)"', rest.rsplit("}", 1)[0]))
    return name, labels, rest.rsplit("}", 1)[1].split()[0]


def main():
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        trusted, rogue = certificates(directory)
        kubelet_routes, kubelet_expected = kubelet(NODE)
        app_spoof = {"cluster": "spoof", "namespace": "spoof", "pod": "spoof", "is_alloy": "true",
                     "exported_namespace": "spoof", "exported_cluster": "spoof", "node": "spoof"} | SPOOF
        event_routes, expected_events = events()
        servers = {
            "ksm": Server({"/metrics": exposition((n, SPOOF | i) for n, i, _ in ksm())}),
            "node_exporter": Server({"/metrics": exposition([("node_load1", SPOOF)])}),
            "app": Server({"/custom": exposition([("app_requests_total", app_spoof | {"path": "/"})]),
                           "/svc": exposition([("svc_requests_total", {"namespace": "spoof", "service": "spoof"} | SPOOF)])}),
            "kubelet": Server(kubelet_routes, trusted, auth=True),
            "rogue": Server(kubelet_routes, rogue, auth=True),
            "apiserver": Server({"/metrics": exposition([("apiserver_request_total", {"verb": "GET", "code": "200"} | SPOOF)])},
                                trusted, auth=True),
            "kube": Server(event_routes),
        }
        app_ports["node_exporter"] = servers["node_exporter"].server.server_port
        try:
            output = run(directory, servers)
        finally:
            for server in servers.values():
                server.close()

    logs = [e for e in output if e["msg"] == "received log entry"]
    lines = [line for e in output if e["msg"] == "received metrics"
             for line in e["metrics"].splitlines() if line and not line.startswith("#")]
    assert lines, output[-20:]

    # Kubelet and API server: direct TLS verified against the cluster CA with the token, never via proxy.
    assert not servers["rogue"].requests, servers["rogue"].requests
    for name in ("kubelet", "apiserver"):
        assert servers[name].requests and all(auth == f"Bearer {TOKEN}" for _, auth in servers[name].requests)
    assert {p for p, _ in servers["kubelet"].requests} == set(kubelet_routes)
    assert not any("proxy" in p for s in servers.values() for p, _ in s.requests)

    pod_logs = [e for e in logs if 'job="kubernetes-events"' not in e["labels"]]
    assert len(pod_logs) == sum(len(c) for _, c in PODS.values()), pod_logs
    assert all(e["entry"] == LINE for e in pod_logs), pod_logs

    def labelset(value):
        return frozenset(dict(re.findall(r'(\w+)="([^"]*)"', value)).items())

    expected_logs = set()
    for ns, (pod, containers) in PODS.items():
        common = dict(cluster=CLUSTER, namespace=ns, pod=pod, service_name=SERVICE_NAMES.get(ns, pod)) | (TENANT if ns == "example-dev" else {})
        for container in containers:
            expected_logs.add(frozenset(dict(common, container=container, is_alloy=str(ns == ALLOY_NAMESPACE).lower()).items()))
    assert {labelset(e["labels"]) for e in pod_logs} == expected_logs, pod_logs
    def structured(entry):
        return json.loads(entry.get("structured_metadata") or "{}")

    for e in pod_logs:
        context = {"node": NODE} | ({"controller_kind": "ReplicaSet", "controller": "web-rs"} if 'pod="web"' in e["labels"] else {})
        assert structured(e) == context, e

    kube_events = [e for e in logs if 'job="kubernetes-events"' in e["labels"]]
    seen = {}
    for e in kube_events:
        entry = json.loads(e["entry"])
        seen[{"web": "pod", NODE: "node", "collector": "alloy", "dns": "forged"}[entry["name"]]] = e
    assert set(seen) == set(expected_events), kube_events
    for key, (labels, metadata) in expected_events.items():
        assert labelset(seen[key]["labels"]) == frozenset(labels.items()), (key, seen[key])
        assert structured(seen[key]) == metadata, (key, seen[key])

    samples = [parse(line) for line in lines]
    # Every metric carries the trusted cluster and the Alloy marker.
    for name, labels, _ in samples:
        assert labels.get("cluster") == CLUSTER, (name, labels)
        assert labels.get("is_alloy") == str(labels.get("namespace") == ALLOY_NAMESPACE).lower(), (name, labels)
        assert not any(v == "spoof" for k, v in labels.items() if k in ACCESS), (name, labels)
    alloy = [(n, l) for n, l, _ in samples if l["job"] == "integrations/self"]
    assert len({n for n, _ in alloy}) > 50 and any(n.startswith("alloy_") for n, _ in alloy)
    assert all(l["namespace"] == ALLOY_NAMESPACE and l["is_alloy"] == "true" and l["service_name"] == "alloy"
               and not set(TENANT) & set(l) for _, l in alloy)

    stamp = {"cluster": CLUSTER}

    def marked(labels):
        return labels | stamp | {"is_alloy": str(labels.get("namespace") == ALLOY_NAMESPACE).lower()}

    app = servers["app"].address
    expected = {(n, frozenset(marked(l).items())) for n, _, l in ksm()} | {
        (n, frozenset(marked(dict(l)).items())) for n, l in kubelet_expected} | {
        ("node_load1", frozenset(marked({"job": "node-exporter", "node": NODE, "instance": NODE}).items())),
        ("apiserver_request_total", frozenset(marked({"job": "apiserver", "instance": servers["apiserver"].address,
                                                      "verb": "GET", "code": "200"}).items())),
        ("app_requests_total", frozenset(marked({"job": "kubernetes-pods", "instance": app, "namespace": "example-dev",
                                                 "pod": "web", "service_name": "example", "path": "/",
                                                 "exported_pod": "spoof", "node": "spoof"} | TENANT).items())),
        ("svc_requests_total", frozenset(marked({"job": "kubernetes-service-endpoints", "instance": app,
                                                 "namespace": "example-dev", "service": "api", "pod": "api-0",
                                                 "exported_service": "spoof"} | TENANT).items())),
    }
    actual = {(n, frozenset(l.items())) for n, l, _ in samples if n not in SCRAPE_SERIES and l["job"] != "integrations/self"}
    assert actual == expected, {"missing": expected - actual, "unexpected": actual - expected}

    up = {(l["job"], l.get("instance")): v for n, l, v in samples if n == "up"}
    jobs = {"kube-state-metrics", "node-exporter", "kubelet", "cadvisor", "kubelet-resource", "kubelet-probes",
            "apiserver", "kubernetes-pods", "kubernetes-service-endpoints", "integrations/self"}
    assert {job for job, _ in up} == jobs, up
    assert all(v == "1" for (job, instance), v in up.items() if instance != "rogue"), up
    assert all(up[(job, "rogue")] == "0" for job in ("kubelet", "cadvisor", "kubelet-resource", "kubelet-probes")), up
    print("Pod logs reached the sink unchanged with trusted labels and structured metadata.")
    print(f"Kubernetes events: {len(seen)} cases; legacy namespaced, node, Alloy and forged involved namespace verified.")
    print(f"{len({n for n, _ in actual})} metric families from KSM, kubelet, cAdvisor, resource, probes, node-exporter, "
          "API server and annotated pods and services: exact label sets verified.")
    print(f"Untrusted kubelet certificate rejected before the token was sent; {len(alloy)} Alloy self-metric samples marked is_alloy=\"true\".")


if __name__ == "__main__":
    main()
