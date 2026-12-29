"""Plan CP3 cutover and renewal with real provider diffs and disposable synthetic state."""

from datetime import datetime, timedelta, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
from threading import Thread


ROOT = Path(__file__).resolve().parents[1]
PLATFORM_ACCOUNT = f"{10:012d}"
MOCK_INGEST_ARN = f"arn:aws:secretsmanager:eu-west-2:{PLATFORM_ACCOUNT}:secret:grafana-cloud/ingest/container-platform-octo-nonlive-ABC123"
SOURCES = {
    "cp3-logs": dict(type="loki", user="123", url="https://logs.example.invalid"),
    "cp3-metrics": dict(type="prometheus", user="456", url="https://metrics.example.invalid/api/prom"),
}
ROTATING = "grafana_cloud_access_policy_rotating_token"
WRITER = f"{ROTATING}.cp3_ingest[0]"
VERSION = "aws_secretsmanager_secret_version.cp3_ingest[0]"
READERS = {uid: f'{ROTATING}.cp3_read["{uid}"]' for uid in SOURCES}
TARGETS = {WRITER: VERSION, **{token: f'grafana_data_source.cp3["{uid}"]' for uid, token in READERS.items()}}


def fixture(directory, port):
    # Mock providers don't run Grafana's time-based CustomizeDiff. Isolate the
    # real resources and substitute only their already-provisioned dependencies.
    access, ingest, readers = [(ROOT / f"grafana-cloud-cp3-{part}.tf").read_text()
                               for part in ("access", "ingest", "readers")]
    config = "\n".join([
        ingest[ingest.index(f'resource "{ROTATING}"'):],
        readers[:readers.index('data "http"')],
        readers[readers.index("removed {"):],
        re.search(r'(?ms)^resource "grafana_data_source" "cp3" .*?^}', access)[0],
    ])
    config = re.sub(r"(?m)^  depends_on = .*$", "", config)
    config = config.replace("grafana_cloud_access_policy.cp3_ingest[0]", "local.writer")
    config = config.replace("grafana_cloud_access_policy.cp3_read[each.key]", "local.readers[each.key]")
    config = config.replace("aws_secretsmanager_secret.cp3_ingest[0].arn", json.dumps(MOCK_INGEST_ARN))
    (directory / "rotation.tf").write_text((ROOT / "grafana-cloud-token-rotation.tf").read_text())
    (directory / "versions.tf").write_text((ROOT / "versions.tf").read_text())
    (directory / "main.tf").write_text(config + f"""
locals {{
  gc_ingest_enabled = true
  gc_ingest_cluster = "container-platform-octo-nonlive"
  gc_cp3_sources = {json.dumps(SOURCES)}
  gc_cp3_existing_uids = toset(keys(local.gc_cp3_sources))
  writer = {{ policy_id = "writer", region = "prod-gb-south-1" }}
  readers = {{ for uid in local.gc_cp3_existing_uids : uid => {{
    policy_id = uid, name = "mojobservabilityproduction-${{uid}}-read", region = "prod-gb-south-1"
  }} }}
}}
provider "grafana" {{
  alias = "cloud"
  cloud_access_policy_token = "synthetic"
  cloud_api_url = "http://127.0.0.1:1"
}}
provider "grafana" {{
  alias = "stack"
  url = "http://127.0.0.1:1"
  auth = "synthetic"
}}
provider "aws" {{
  region = "eu-west-2"
  access_key = "synthetic"
  secret_key = "synthetic"
  skip_credentials_validation = true
  skip_requesting_account_id = true
  skip_metadata_api_check = true
  endpoints {{ secretsmanager = "http://127.0.0.1:{port}" }}
}}
""")


class SecretsManager(BaseHTTPRequestHandler):
    """Capture the real AWS provider's write-only payload, which cannot be read from a plan."""

    def log_message(self, *_):
        pass

    def do_POST(self):
        action = self.headers["X-Amz-Target"].removeprefix("secretsmanager.")
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        body = {"ARN": self.server.secret_arn}
        if action == "PutSecretValue":
            self.server.writes.append(request)
            body["VersionId"] = request["ClientRequestToken"]
        elif action == "ListSecretVersionIds":
            body["Versions"] = [{"VersionId": self.server.writes[-1]["ClientRequestToken"],
                                 "VersionStages": ["AWSCURRENT"]}]
        else:
            return self.send_error(400, action)
        response = json.dumps(body).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/x-amz-json-1.1")
        self.send_header("Content-Length", str(len(response)))
        self.end_headers()
        self.wfile.write(response)


def resource(kind, name, provider, instances, schema=0):
    # State written by Terraform includes sensitivity paths, even on a refresh-free plan.
    sensitive = {
        ROTATING: ["token"],
        "grafana_data_source": ["http_headers", "secure_json_data_encoded"],
        "aws_secretsmanager_secret_version": ["secret_binary", "secret_string", "secret_string_wo"],
    }
    paths = [[{"type": "get_attr", "value": key}] for key in sensitive.get(kind, [])]
    return dict(mode="managed", type=kind, name=name, provider=provider, instances=[
        dict(index_key=key, schema_version=schema, attributes=values, sensitive_attributes=paths)
        for key, values in instances.items()
    ])


def main():
    with tempfile.TemporaryDirectory() as tmp, ThreadingHTTPServer(("127.0.0.1", 0), SecretsManager) as server:
        directory = Path(tmp)
        fixture(directory, server.server_port)

        def terraform(*args):
            result = subprocess.run(["terraform", *args], cwd=tmp, capture_output=True, text=True,
                                    env={"HOME": tmp, "PATH": os.environ["PATH"], "TF_INPUT": "0"}, timeout=120)
            if result.returncode:
                raise AssertionError(result.stdout + result.stderr)
            return result.stdout

        def plan(resources):
            state = {"version": 4, "serial": 1, "resources": resources}
            (directory / "terraform.tfstate").write_text(json.dumps(state))
            output = terraform("plan", "-refresh=false", "-no-color", "-out=local.plan")
            assert "synthetic-token-" not in output
            changes = json.loads(terraform("show", "-json", "local.plan"))["resource_changes"]
            return {c["address"]: c["change"] for c in changes if c["change"]["actions"] != ["no-op"]}

        terraform("init", "-backend=false", f"-plugin-dir={ROOT / '.terraform/providers'}")
        (directory / "delivery.tftest.hcl").write_text("""
mock_provider "grafana" { alias = "stack" }
mock_provider "grafana" {
  alias = "cloud"
  mock_resource "grafana_cloud_access_policy_rotating_token" {
    defaults = { expires_at = "2027-03-11T10:00:00Z", token = "synthetic-token-reader" }
  }
}
override_resource {
  target = grafana_cloud_access_policy_rotating_token.cp3_ingest[0]
  values = { expires_at = "2027-03-11T10:00:00Z", token = "synthetic-token-writer" }
}
run "deliver" {}
run "unchanged" {}
""")
        server.secret_arn = MOCK_INGEST_ARN
        server.writes = []
        thread = Thread(target=server.serve_forever)
        thread.start()
        try:
            terraform("test", "-no-color")
        finally:
            server.shutdown()
            thread.join()
        write, = server.writes
        assert write["SecretId"] == MOCK_INGEST_ARN and write["SecretString"] == "synthetic-token-writer"
        assert "VersionStages" not in write  # AWS moves AWSCURRENT and AWSPREVIOUS automatically.
        print("Alloy delivery: one raw writer token, default staging, no rewrite on repeat")

        grafana = 'provider["registry.terraform.io/grafana/grafana"]'
        builtin = 'provider["terraform.io/builtin/terraform"]'
        sources = {uid: dict(id=f"1:{uid}", org_id="1", uid=uid, name=uid, type=s["type"], url=s["url"],
                             access_mode="proxy", basic_auth_enabled=True, basic_auth_username=s["user"],
                             json_data_encoded='{"timeout":30}', is_default=False)
                   for uid, s in SOURCES.items()}
        existing = resource("grafana_data_source", "cp3", grafana + ".stack", sources, schema=1)
        cutover = plan([
            existing,
            resource("terraform_data", "cp3_ingest_bootstrap", builtin, {0: {"id": "old-writer"}}),
            resource("terraform_data", "gc_cp3_reader", builtin, {uid: {"id": uid} for uid in SOURCES}),
        ])
        expected = {addr: ["create"] for addr in [*TARGETS, VERSION]}
        expected.update({TARGETS[token]: ["update"] for token in READERS.values()})
        expected["terraform_data.cp3_ingest_bootstrap[0]"] = ["forget"]
        expected.update({f'terraform_data.gc_cp3_reader["{uid}"]': ["forget"] for uid in SOURCES})
        actions = {addr: change["actions"] for addr, change in cutover.items()}
        assert actions == expected, actions
        for token in TARGETS:
            settings = cutover[token]["after"]
            assert settings["expire_after"] == "1440h" and settings["early_rotation_window"] == "720h"
            assert settings["delete_on_destroy"] is False
        for uid, token in READERS.items():
            change = cutover[TARGETS[token]]
            assert change["after_unknown"]["secure_json_data_encoded"]
            assert change["after_sensitive"]["secure_json_data_encoded"]
            for key in ("id", "uid", "url", "access_mode", "basic_auth_username", "type", "json_data_encoded"):
                assert change["after"][key] == sources[uid][key]
        print("CP3 cutover: 4 add, 2 in-place password changes, 3 bootstrap markers forgotten, 0 destroy")

        now = datetime.now(timezone.utc).replace(microsecond=0)
        for due in (set(), {WRITER}, *({token} for token in READERS.values()), set(TARGETS)):
            tokens = {}
            for addr in TARGETS:
                expiry = now + timedelta(days=29 if addr in due else 31)
                attrs = cutover[addr]["after"]
                name = f'{attrs["name_prefix"]}-{int(expiry.timestamp())}'
                tokens[addr] = attrs | dict(id=f"prod-gb-south-1:{name}", name=name, display_name=name,
                                            token=f"synthetic-token-{name}", expires_at=expiry.isoformat(),
                                            ready_for_rotation=False)
            for uid, token in READERS.items():
                sources[uid]["secure_json_data_encoded"] = json.dumps({"basicAuthPassword": tokens[token]["token"]})
            revision = int(datetime.fromisoformat(tokens[WRITER]["expires_at"]).strftime("%Y%m%d%H%M%S"))
            version = dict(id=f"{MOCK_INGEST_ARN}|current", secret_id=MOCK_INGEST_ARN,
                           secret_arn=MOCK_INGEST_ARN, version_id="current",
                           region="eu-west-2", version_stages=["AWSCURRENT"], has_secret_string_wo=True,
                           secret_string_wo_version=revision)
            changes = plan([
                existing,
                resource(ROTATING, "cp3_ingest", grafana + ".cloud", {0: tokens[WRITER]}),
                resource(ROTATING, "cp3_read", grafana + ".cloud", {uid: tokens[t] for uid, t in READERS.items()}),
                resource("aws_secretsmanager_secret_version", "cp3_ingest",
                         'provider["registry.terraform.io/hashicorp/aws"]', {0: version}),
            ])
            actions = {addr: change["actions"] for addr, change in changes.items()}
            expected = {token: ["delete", "create"] for token in due}
            expected.update({TARGETS[t]: ["delete", "create"] if t == WRITER else ["update"] for t in due})
            assert actions == expected, (due, actions)
            print("Renewal:", ", ".join(sorted(due)) or "no changes outside the window")


if __name__ == "__main__":
    main()
