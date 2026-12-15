"""Check the real Git Sync configuration with local APIs and synthetic credentials."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import base64
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile
from threading import Thread
import zipfile


ROOT = Path(__file__).resolve().parents[1]
PRIVATE_KEY = "synthetic-git-sync-private-key-not-a-real-pem"
SIGNING_KEY = "synthetic-ssh-signing-key-not-a-real-private-key\nsecond-line"
SECRETS = [value for key in (PRIVATE_KEY, SIGNING_KEY)
           for value in (key, base64.b64encode(key.encode()).decode())]
SIGNING_SECRET = "grafana-cloud/git-sync/commit-signing-key"
CONTAINERS = {
    "grafana_cloud_git_sync_github_app_id": "grafana-cloud/git-sync/github-app-id",
    "grafana_cloud_git_sync_github_app_installation_id": "grafana-cloud/git-sync/github-app-installation-id",
    "grafana_cloud_git_sync_private_key": "grafana-cloud/git-sync/github-app-private-key",
    "grafana_cloud_git_sync_commit_signing_key": SIGNING_SECRET,
}


class SecretsManager(BaseHTTPRequestHandler):
    """Minimal stateful Secrets Manager stub. Values are only ever set by the test, never by Terraform."""

    calls = []
    arns = {}
    values = {}
    created = {}
    version_ids = {}

    def log_message(self, *_):
        pass

    def reply(self, body, status=200):
        response = json.dumps(body).encode()
        self.send_response(status)
        self.send_header("Content-Type", "application/x-amz-json-1.1")
        self.send_header("Content-Length", str(len(response)))
        self.end_headers()
        self.wfile.write(response)

    def do_POST(self):
        action = self.headers["X-Amz-Target"].removeprefix("secretsmanager.")
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        self.calls.append((action, request))
        if action == "CreateSecret":
            assert not {"SecretString", "SecretBinary"} & request.keys(), request
            name = request["Name"]
            self.arns[name] = f"arn:aws:secretsmanager:eu-west-2:000000000001:secret:{name}-ABCDEF"
            return self.reply({"ARN": self.arns[name], "Name": name})
        if action == "ListSecrets":
            prefixes = [value for item in request.get("Filters", []) for value in item["Values"]]
            return self.reply({"SecretList": [
                {"ARN": arn, "Name": name} for name, arn in self.arns.items()
                if any(name.startswith(prefix) for prefix in prefixes)
            ]})
        name = next((key for key, arn in self.arns.items() if request.get("SecretId") in (key, arn)), None)
        if name is None:
            return self.reply({"__type": "ResourceNotFoundException", "Message": "not found"}, 400)
        body = {"ARN": self.arns[name], "Name": name}
        version = {"VersionId": self.version_ids.get(name, "version-" + str(self.created.get(name))), "VersionStages": ["AWSCURRENT"],
                   "CreatedDate": self.created.get(name)}
        if action == "DescribeSecret":
            return self.reply(body | {"Tags": [], "VersionIdsToStages": {}})
        if action == "GetResourcePolicy":
            return self.reply(body)
        if action == "ListSecretVersionIds":
            return self.reply(body | {"Versions": [version] if name in self.values else []})
        if action == "GetSecretValue" and name in self.values:
            return self.reply(body | version | {"SecretString": self.values[name]})
        return self.reply({"__type": "ResourceNotFoundException", "Message": action}, 400)


def value_reads():
    return {request["SecretId"] for action, request in SecretsManager.calls if action == "GetSecretValue"}


def extract(path, header):
    source = (ROOT / path).read_text()
    start = source.index(header)
    return source[start:source.index("\n}\n", start) + 3]


def main():
    server = ThreadingHTTPServer(("127.0.0.1", 0), SecretsManager)
    thread = Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        with tempfile.TemporaryDirectory(prefix="grafana-git-sync-tests-") as temporary:
            directory = Path(temporary)
            # Copy the real Git Sync file, provider and containers; stub only pre-existing stack dependencies.
            secrets_manager = (ROOT / "secrets-manager.tf").read_text()
            git_sync_section = secrets_manager.split("# Grafana Cloud Git Sync", 1)[1].split("# Placeholder values", 1)[0]
            assert "aws_secretsmanager_secret_version" not in git_sync_section
            source = "\n".join(
                [(ROOT / "grafana-cloud-git-sync.tf").read_text(),
                 extract("providers.tf", "# Same Terraform-managed Admin token")]
                + [extract("secrets-manager.tf", f'resource "aws_secretsmanager_secret" "{name}"') for name in CONTAINERS]
            )
            assert "grafana_cloud_stack_service_account_token.terraform.key" in source
            assert "create = ephemeral.aws_secretsmanager_secret_version.grafana_cloud_git_sync_signing[0].secret_string" in source
            (directory / "git-sync.tf").write_text(
                source.replace("grafana_cloud_stack_service_account_token.terraform.key", "local.stack.token")
                .replace("grafana_cloud_stack.observability_platform", "local.stack")
                .replace("development = null", "development = var.development_signer")
                .replace("production  = null", "production  = var.production_signer")
            )
            (directory / "fixture.tf").write_text(f"""
terraform {{
  required_providers {{
    aws = {{ source = "hashicorp/aws", version = "= 6.75.0" }}
    grafana = {{ source = "grafana/grafana", version = "= 4.57.0" }}
  }}
}}
variable "environment" {{ type = string }}
variable "development_signer" {{
  type = object({{ name = string, email = string }})
  default = null
}}
variable "production_signer" {{
  type = object({{ name = string, email = string }})
  default = null
}}
locals {{
  environment = var.environment
  stack = {{ id = "12345", url = "http://127.0.0.1:{server.server_port}", token = "synthetic-existing-stack-token" }}
}}
provider "aws" {{
  region = "eu-west-2"
  access_key = "synthetic"
  secret_key = "synthetic"
  skip_credentials_validation = true
  skip_requesting_account_id = true
  skip_metadata_api_check = true
  endpoints {{ secretsmanager = "http://127.0.0.1:{server.server_port}" }}
}}
""")
            # Never inherit real credentials, provider defaults or debug logging.
            environment = {
                key: value for key, value in os.environ.items()
                if not key.startswith(("AWS_", "GRAFANA_", "TF_", "TFE_"))
            } | {"TF_IN_AUTOMATION": "1", "AWS_EC2_METADATA_DISABLED": "true", "AWS_MAX_ATTEMPTS": "1"}

            def terraform(*arguments, check=True):
                result = subprocess.run(["terraform", *arguments], cwd=directory, env=environment,
                                        capture_output=True, text=True, timeout=180)
                if check and result.returncode:
                    raise RuntimeError(result.stdout + result.stderr)
                return result

            def plan(target, signer=None, production_signer=None):
                SecretsManager.calls.clear()
                (directory / "inputs.auto.tfvars.json").write_text(json.dumps({
                    "environment": target, "development_signer": signer, "production_signer": production_signer,
                }))
                terraform("plan", "-input=false", "-no-color", "-out=plan")
                plan_json = terraform("show", "-json", "plan").stdout
                with zipfile.ZipFile(directory / "plan") as archive:
                    contents = [archive.read(entry) for entry in archive.namelist()]
                # Inspect every uncompressed saved-plan entry, not just its redacted text view.
                assert all(secret not in plan_json for secret in SECRETS)
                assert all(secret.encode() not in content for content in contents for secret in SECRETS)
                assert "PutSecretValue" not in {action for action, _ in SecretsManager.calls}
                parsed = json.loads(plan_json)
                return parsed, [change for change in parsed.get("resource_changes", [])
                                if change["change"]["actions"] != ["no-op"]]

            terraform("init", "-backend=false", "-input=false", "-no-color")
            terraform("validate", "-no-color")
            schema = json.loads(terraform("providers", "schema", "-json").stdout)["provider_schemas"]
            assert schema["registry.terraform.io/grafana/grafana"]["resource_schemas"][
                "grafana_apps_provisioning_connection_v0alpha1"
            ]["block"]["block_types"]["secure"]["block"]["attributes"]["private_key"]["write_only"]
            assert schema["registry.terraform.io/grafana/grafana"]["resource_schemas"][
                "grafana_apps_provisioning_repository_v0alpha1"
            ]["block"]["block_types"]["secure"]["block"]["attributes"]["commit_signing_key"]["write_only"]

            # First deploy: only empty containers, no values, versions or value reads.
            for target in ("development", "production"):
                _, changes = plan(target)
                assert sorted((change["type"], change["change"]["actions"], change["change"]["after"]["name"])
                              for change in changes) == sorted(
                    ("aws_secretsmanager_secret", ["create"], name) for name in CONTAINERS.values()), changes
                assert not value_reads()
            SecretsManager.calls.clear()
            terraform("apply", "-input=false", "-no-color", "plan")
            assert not value_reads()
            print("bootstrap: four empty containers planned and created; no versions or value reads")

            # Containers exist but are empty or partially populated: still nothing to do.
            for populated in ({}, {"grafana-cloud/git-sync/github-app-id": "12345",
                                   "grafana-cloud/git-sync/github-app-installation-id": "67890"}):
                SecretsManager.values = populated
                _, changes = plan("development")
                assert not changes and not value_reads(), changes
            print("partially populated: no Git Sync resources and no value reads")

            SecretsManager.values = {
                "grafana-cloud/git-sync/github-app-id": "12345\n",
                "grafana-cloud/git-sync/github-app-installation-id": "67890",
                "grafana-cloud/git-sync/github-app-private-key": PRIVATE_KEY,
            }
            SecretsManager.created = {name: 1765000000 for name in CONTAINERS.values()}
            for target in ("development", "production"):
                parsed, changes = plan(target)
                assert sorted(change["type"] for change in changes) == [
                    "grafana_apps_provisioning_connection_v0alpha1", "grafana_apps_provisioning_repository_v0alpha1"]
                assert all(change["change"]["actions"] == ["create"] for change in changes)
                after = {change["type"]: change["change"]["after"] for change in changes}
                connection = after["grafana_apps_provisioning_connection_v0alpha1"]
                assert connection["spec"]["github"] == {"app_id": "12345", "installation_id": "67890"}
                assert connection["spec"]["url"] == "https://github.com/settings/installations/67890"
                assert connection["secure_version"] == 20251206054640
                repository = after["grafana_apps_provisioning_repository_v0alpha1"]["spec"]
                assert repository["github"] == {
                    "url": "https://github.com/ministryofjustice/observability-platform-dashboards",
                    "branch": "main", "path": target + "/",
                } | {key: value for key, value in repository["github"].items()
                     if key not in {"url", "branch", "path"}}
                assert repository["workflows"] == ["branch"]
                assert repository["sync"] == {"enabled": True, "target": "folder", "interval_seconds": 300}
                assert value_reads() == {SecretsManager.arns[name] for name in CONTAINERS.values() if name != SIGNING_SECRET}
                provider = parsed["configuration"]["provider_config"]["grafana.git-sync"]["expressions"]
                assert provider["auth"]["references"] == ["local.stack.token", "local.stack"]
                assert provider["stack_id"]["references"] == ["local.stack.id", "local.stack"]
                print(f"{target}: connection and enabled branch-PR folder sync of {target}/ on main planned")

            signer = {"name": "Synthetic Signer", "email": "signer@example.invalid"}
            SecretsManager.values[SIGNING_SECRET] = SIGNING_KEY
            parsed, changes = plan("development", signer)
            repository = next(change["change"]["after"] for change in changes
                              if change["type"].endswith("repository_v0alpha1"))
            assert {key: repository["spec"]["commit"][key] for key in ("signing_method", "signer_name", "signer_email")} == {
                "signing_method": "ssh", "signer_name": signer["name"], "signer_email": signer["email"],
            }, repository["spec"]["commit"]
            assert repository["secure_version"] == int(hashlib.sha256(b"version-1765000000").hexdigest()[:12], 16)
            assert SecretsManager.arns[SIGNING_SECRET] in value_reads()
            signing_config = parsed["configuration"]["root_module"]["resources"]
            repository_config = next(resource for resource in signing_config
                                     if resource["type"].endswith("repository_v0alpha1"))
            assert "base64encode" not in json.dumps(repository_config)
            _, changes = plan("production", signer)
            repository = next(change["change"]["after"] for change in changes
                              if change["type"].endswith("repository_v0alpha1"))
            assert not repository["spec"].get("commit") and SecretsManager.arns[SIGNING_SECRET] not in value_reads()
            _, changes = plan("production", production_signer=signer)
            repository = next(change["change"]["after"] for change in changes
                              if change["type"].endswith("repository_v0alpha1"))
            assert repository["spec"]["commit"]["signer_email"] == signer["email"]
            assert SecretsManager.arns[SIGNING_SECRET] in value_reads()

            SecretsManager.created[SIGNING_SECRET] = 1765500000
            _, changes = plan("development", signer)
            assert next(change["change"]["after"]["secure_version"] for change in changes
                        if change["type"].endswith("repository_v0alpha1")) == int(
                            hashlib.sha256(b"version-1765500000").hexdigest()[:12], 16)
            SecretsManager.version_ids[SIGNING_SECRET] = "different-version-same-second"
            _, changes = plan("development", signer)
            assert next(change["change"]["after"]["secure_version"] for change in changes
                        if change["type"].endswith("repository_v0alpha1")) == int(
                            hashlib.sha256(b"different-version-same-second").hexdigest()[:12], 16)
            print("SSH signing: development only, write-only raw key and AWSCURRENT rotation planned")

            del SecretsManager.values[SIGNING_SECRET]
            (directory / "inputs.auto.tfvars.json").write_text(json.dumps({
                "environment": "development", "development_signer": signer,
            }))
            result = terraform("plan", "-input=false", "-no-color", check=False)
            assert result.returncode and "Git Sync signing requires" in result.stderr, result.stderr
            SecretsManager.values[SIGNING_SECRET] = SIGNING_KEY
            print("missing signing AWSCURRENT rejected for configured signer")

            SecretsManager.created["grafana-cloud/git-sync/github-app-private-key"] = 1765500000
            _, changes = plan("development")
            assert next(change["change"]["after"]["secure_version"] for change in changes
                        if change["type"].endswith("connection_v0alpha1")) == 20251212004000
            print("rotation: a new AWSCURRENT PEM version advances secure_version")

            SecretsManager.values["grafana-cloud/git-sync/github-app-id"] = "not-an-id"
            (directory / "inputs.auto.tfvars.json").write_text(json.dumps({"environment": "development"}))
            result = terraform("plan", "-input=false", "-no-color", check=False)
            assert result.returncode and "Resource precondition failed" in result.stderr, result.stderr
            SecretsManager.values["grafana-cloud/git-sync/github-app-id"] = "12345"
            print("non-numeric App ID rejected")

            (directory / "git-sync.tftest.hcl").write_text("""
mock_provider "grafana" {
  alias = "git-sync"
}
run "mock_state" {
  command = apply
  assert {
    condition = grafana_apps_provisioning_connection_v0alpha1.git_sync[0].secure.private_key == null
    error_message = "The write-only private key must not be present in state."
  }
}
run "unsigned_noop" {
  command = plan
}
run "enable_signing" {
  command = plan
  variables {
    development_signer = { name = "Synthetic Signer", email = "signer@example.invalid" }
  }
  assert {
    condition = grafana_apps_provisioning_repository_v0alpha1.git_sync[0].spec.commit.signing_method == "ssh"
    error_message = "Signing must be enabled on the existing repository."
  }
}
run "signed_state" {
  command = apply
  variables {
    development_signer = { name = "Synthetic Signer", email = "signer@example.invalid" }
  }
  assert {
    condition = grafana_apps_provisioning_repository_v0alpha1.git_sync[0].secure.commit_signing_key == null
    error_message = "The write-only signing key must not be present in state."
  }
}
run "missing_current_after_signing" {
  command = plan
  variables {
    development_signer = { name = "Synthetic Signer", email = "signer@example.invalid" }
  }
  override_data {
    target = data.aws_secretsmanager_secret_versions.grafana_cloud_git_sync_signing[0]
    values = { versions = [] }
  }
  expect_failures = [grafana_apps_provisioning_repository_v0alpha1.git_sync]
}
""")
            # Terraform test creates only in-memory mock Grafana resources against the local stub, never a live apply.
            test_result = terraform("test", "-json", "-verbose").stdout
            assert all(secret not in test_result for secret in SECRETS)
            events = [json.loads(line) for line in test_result.splitlines()]
            assert any(event.get("type") == "test_state" for event in events)
            assert any(event.get("@message", "").startswith("Success!") for event in events), test_result[-2000:]
            unsigned_plan = next(event["test_plan"] for event in events if event.get("type") == "test_plan"
                                 and event.get("@testrun") == "unsigned_noop")
            assert next(change["change"]["actions"] for change in unsigned_plan["resource_changes"]
                        if change["type"].endswith("repository_v0alpha1")) == ["no-op"]
            planned_updates = [event for event in events if event.get("type") == "test_plan"
                               and event.get("@testrun") == "enable_signing"]
            assert planned_updates, [(event.get("type"), list(event.keys())) for event in events]
            changes = planned_updates[0]["test_plan"]["resource_changes"]
            assert next(change["change"]["actions"] for change in changes
                        if change["type"].endswith("repository_v0alpha1")) == ["update"], changes
            print("write-only PEM and SSH signing key absent from mock state")
    finally:
        server.shutdown()
        server.server_close()
        thread.join()


if __name__ == "__main__":
    main()
