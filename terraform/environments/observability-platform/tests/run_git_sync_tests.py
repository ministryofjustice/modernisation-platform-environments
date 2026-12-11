"""Check the real Git Sync configuration with local APIs and synthetic credentials."""

from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import base64
import json
import os
from pathlib import Path
import subprocess
import tempfile
from threading import Thread
import zipfile


ROOT = Path(__file__).resolve().parents[1]
PRIVATE_KEY = "synthetic-git-sync-private-key-not-a-real-pem"
STACK_TOKEN = "synthetic-git-sync-stack-token-not-a-real-token"
SECRET_PREFIX = "grafana-cloud/git-sync/"


class SecretAPI(BaseHTTPRequestHandler):
    calls = []

    def log_message(self, *_):
        pass

    def do_POST(self):
        assert self.headers["X-Amz-Target"] == "secretsmanager.GetSecretValue"
        request = json.loads(self.rfile.read(int(self.headers["Content-Length"])))
        name = request["SecretId"]
        assert request.get("VersionStage", "AWSCURRENT") == "AWSCURRENT"
        assert name in {
            SECRET_PREFIX + "github-app-private-key",
            SECRET_PREFIX + "stack-api-token",
        }, name
        self.calls.append(name)
        response = json.dumps({
            "ARN": f"arn:aws:secretsmanager:eu-west-2:000000000001:secret:{name}-ABCDEF",
            "Name": name,
            "VersionId": "00000000-0000-0000-0000-000000000001",
            "SecretString": PRIVATE_KEY if name.endswith("private-key") else STACK_TOKEN,
            "VersionStages": ["AWSCURRENT"],
            "CreatedDate": 1700000000,
        }).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/x-amz-json-1.1")
        self.send_header("Content-Length", str(len(response)))
        self.end_headers()
        self.wfile.write(response)


def main():
    server = ThreadingHTTPServer(("127.0.0.1", 0), SecretAPI)
    thread = Thread(target=server.serve_forever, daemon=True)
    thread.start()
    try:
        with tempfile.TemporaryDirectory(prefix="grafana-git-sync-tests-") as temporary:
            directory = Path(temporary)
            # Isolate only the pre-existing stack dependency; keep all new logic unchanged.
            providers = (ROOT / "providers.tf").read_text()
            start = providers.index("# The existing stack provider uses")
            end = providers.index("\n}\n", start) + 3
            source = (ROOT / "grafana-cloud-git-sync.tf").read_text() + "\n" + providers[start:end]
            assert "grafana_cloud_stack.observability_platform.id" in source
            assert "grafana_cloud_stack.observability_platform.url" in source
            (directory / "git-sync.tf").write_text(
                source.replace("grafana_cloud_stack.observability_platform", "local.stack")
            )
            (directory / "fixture.tf").write_text(f"""
terraform {{
  required_providers {{
    aws = {{ source = "hashicorp/aws", version = "= 6.75.0" }}
    grafana = {{ source = "grafana/grafana", version = "= 4.57.0" }}
  }}
}}
variable "environment" {{ type = string }}
locals {{
  environment = var.environment
  stack = {{ id = "12345", url = "http://127.0.0.1:{server.server_port}" }}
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
            } | {
                "TF_IN_AUTOMATION": "1",
                "AWS_EC2_METADATA_DISABLED": "true",
                "AWS_MAX_ATTEMPTS": "1",
            }

            def terraform(*arguments, check=True):
                result = subprocess.run(
                    ["terraform", *arguments], cwd=directory, env=environment,
                    capture_output=True, text=True, timeout=120,
                )
                if check and result.returncode:
                    raise RuntimeError(result.stdout + result.stderr)
                return result

            terraform("init", "-backend=false", "-input=false", "-no-color")
            terraform("validate", "-no-color")
            schema = json.loads(terraform("providers", "schema", "-json").stdout)["provider_schemas"]
            grafana = schema["registry.terraform.io/grafana/grafana"]
            secure = grafana["resource_schemas"][
                "grafana_apps_provisioning_connection_v0alpha1"
            ]["block"]["block_types"]["secure"]["block"]["attributes"]["private_key"]
            assert secure["write_only"]
            assert "aws_secretsmanager_secret_version" in schema[
                "registry.terraform.io/hashicorp/aws"
            ]["ephemeral_resource_schemas"]

            configuration = {
                "development": {"app_id": "12345", "installation_id": "67890"},
                "production": {"app_id": "12345", "installation_id": "67890"},
            }
            for name, target, opt_in, expected, sync in (
                ("disabled-development", "development", {}, 0, False),
                ("disabled-production", "production", {}, 0, False),
                ("development-only", "production", {"development": configuration["development"]}, 0, False),
                ("development", "development", configuration, 2, False),
                ("production", "production", configuration, 2, False),
                ("explicit-sync", "development", {"development": configuration["development"] | {"sync_enabled": True}}, 2, True),
            ):
                SecretAPI.calls.clear()
                (directory / "inputs.auto.tfvars.json").write_text(json.dumps({
                    "environment": target, "grafana_cloud_git_sync": opt_in,
                }))
                terraform("plan", "-input=false", "-no-color", "-out=plan")
                plan_json = terraform("show", "-json", "plan").stdout
                plan = json.loads(plan_json)
                changes = plan.get("resource_changes", [])
                assert len(changes) == expected, (name, changes)
                assert all(change["change"]["actions"] == ["create"] for change in changes)
                if expected:
                    repository = next(change["change"]["after"] for change in changes
                                      if change["type"].endswith("repository_v0alpha1"))
                    assert repository["spec"]["github"]["path"] == target + "/"
                    assert repository["spec"]["github"]["branch"] == "main"
                    assert repository["spec"]["github"]["url"] == (
                        "https://github.com/ministryofjustice/observability-platform-dashboards"
                    )
                    assert repository["spec"]["workflows"] == []
                    assert repository["spec"]["sync"] == {
                        "enabled": sync, "target": "folder", "interval_seconds": 300,
                    }
                    assert repository["spec"]["connection"]["name"] == (
                        "observability-platform-dashboards-github"
                    )
                    assert set(SecretAPI.calls) == {
                        SECRET_PREFIX + "github-app-private-key", SECRET_PREFIX + "stack-api-token",
                    }
                else:
                    assert not SecretAPI.calls, (name, SecretAPI.calls)
                # Inspect every uncompressed saved-plan entry, not just its redacted text view.
                secrets = [PRIVATE_KEY, STACK_TOKEN, base64.b64encode(PRIVATE_KEY.encode()).decode()]
                with zipfile.ZipFile(directory / "plan") as archive:
                    contents = [archive.read(entry) for entry in archive.namelist()]
                assert all(secret not in plan_json for secret in secrets)
                assert all(secret.encode() not in content for content in contents for secret in secrets)
                providers = plan["configuration"]["provider_config"]
                assert providers["grafana.git-sync"]["expressions"]["stack_id"]["references"] == ["local.stack.id", "local.stack"]
                assert "ephemeral.aws_secretsmanager_secret_version.grafana_cloud_git_sync_stack_api_token" in (
                    providers["grafana.git-sync"]["expressions"]["auth"]["references"]
                )
                print(f"{name}: safe scope, opt-in and credential-free saved plan verified")

            for invalid in (
                {"staging": configuration["development"]},
                {"development": configuration["development"] | {"app_id": "not-an-id"}},
                {"development": configuration["development"] | {"private_key_version": 0}},
                {"development": configuration["development"] | {"private_key_version": 1.5}},
                {"development": configuration["development"] | {"private_key_secret_id": ""}},
                {"development": None},
            ):
                (directory / "inputs.auto.tfvars.json").write_text(json.dumps({
                    "environment": "production", "grafana_cloud_git_sync": invalid,
                }))
                result = terraform("plan", "-input=false", "-no-color", check=False)
                assert result.returncode != 0 and "Invalid value for variable" in result.stderr
            print("Invalid environments, IDs, secret identifiers and rotation versions rejected")

            (directory / "inputs.auto.tfvars.json").write_text(json.dumps({
                "environment": "development",
                "grafana_cloud_git_sync": {"development": configuration["development"]},
            }))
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
run "rotate_private_key" {
  command = plan
  variables {
    grafana_cloud_git_sync = {
      development = {
        app_id = "12345"
        installation_id = "67890"
        private_key_version = 2
      }
    }
  }
  assert {
    condition = grafana_apps_provisioning_connection_v0alpha1.git_sync[0].secure_version == 2
    error_message = "Rotation must advance secure_version."
  }
}
""")
            # Terraform test creates only in-memory mock Grafana resources, never a live apply.
            test_result = terraform("test", "-json", "-verbose").stdout
            assert all(secret not in test_result for secret in secrets)
            events = [json.loads(line) for line in test_result.splitlines()]
            assert any(event.get("type") == "test_state" for event in events)
            print("Write-only key absent from mock state; explicit rotation version verified")
    finally:
        server.shutdown()
        server.server_close()
        thread.join()


if __name__ == "__main__":
    main()
