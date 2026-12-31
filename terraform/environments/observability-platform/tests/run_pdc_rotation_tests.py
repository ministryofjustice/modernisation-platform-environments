"""Exercise the real PDC resources with mocks, synthetic state and a loopback secret endpoint."""

from datetime import datetime, timedelta, timezone
from http.server import ThreadingHTTPServer
import json
import os
from pathlib import Path
import re
import runpy
import shutil
import subprocess
import tempfile
from threading import Thread
from unittest.mock import Mock, patch
from uuid import uuid4

from run_cp3_ingest_tests import PLATFORM_ACCOUNT, ROTATING, SecretsManager, resource


ROOT = Path(__file__).resolve().parents[1]
FIXTURE = ROOT / "tests" / "pdc-rotation"
HELPER = ROOT / "contrib" / "refresh-pdc-agents.py"
ACCOUNT = "new-development"
ROLE = "grafana-pdc-token-rotator"
TENANT_ACCOUNT = f"{21:012d}"
IAM = f"arn:aws:iam::{PLATFORM_ACCOUNT}"
MOCK_PDC_ARN = f"arn:aws:secretsmanager:eu-west-2:{PLATFORM_ACCOUNT}:secret:grafana-cloud/pdc/{TENANT_ACCOUNT}-ABCDEF"
AWS = 'provider["registry.terraform.io/hashicorp/aws"]'
GRAFANA = 'provider["registry.terraform.io/grafana/grafana"].cloud'
BUILTIN = 'provider["terraform.io/builtin/terraform"]'


def terraform(directory, *args, failure=None):
    env = {"HOME": str(directory), "PATH": str(directory) + os.pathsep + os.environ["PATH"],
           "PDC_CALLS": str(directory / "calls"), "TF_INPUT": "0", "AWS_EC2_METADATA_DISABLED": "true",
           "TF_VAR_first_mock_tenant": TENANT_ACCOUNT}
    result = subprocess.run(["terraform", *args], cwd=directory, env=env, capture_output=True,
                            text=True, timeout=240)
    output = result.stdout + result.stderr
    if failure:
        assert result.returncode and failure in output, output
    elif result.returncode:
        raise AssertionError(output)
    return result.stdout


def initialise(directory, cache):
    for name in ("versions.tf", "grafana-cloud-token-rotation.tf"):
        shutil.copyfile(ROOT / name, directory / name)
    plugins = [f"-plugin-dir={cache}"] if cache.is_dir() else []
    terraform(directory, "init", "-backend=false", "-no-color", *plugins)
    terraform(directory, "validate", "-no-color")


def mocked(directory):
    for name in ("grafana-cloud-stack.tf", "grafana-cloud-pdc-accounts.tf",
                 "grafana-cloud-pdc-rotation.tf", "grafana-cloud-pdc-handoff.tf"):
        shutil.copyfile(ROOT / name, directory / name)
    for path in FIXTURE.glob("*.tf"):
        shutil.copyfile(path, directory / path.name)
    config = directory / "configuration"
    shutil.copytree(FIXTURE / "configuration", config)
    shutil.copy(ROOT / "grafana-cloud-tenant-environment-configurations.tf", config)
    module = Path("modules/grafana-cloud/tenant-configuration")
    shutil.copytree(ROOT / module, config / module, ignore=shutil.ignore_patterns(".terraform*", "tests"))
    (directory / "contrib").mkdir()
    shutil.copy(HELPER, directory / "contrib")
    # Mock provider defaults must be literals. Render IDs only in the disposable root.
    def render(source):
        return ((FIXTURE / source).read_text()
                .replace("@MOCK_PLATFORM_ACCOUNT@", PLATFORM_ACCOUNT)
                .replace("@MOCK_TENANT_ACCOUNT@", TENANT_ACCOUNT)
                .replace("@MOCK_KEY_ID@", str(uuid4())))

    stub = directory / "aws"
    stub.write_text(render("aws-stub.py"))
    stub.chmod(0o700)

    (directory / "metadata.tftest.hcl").write_text(render("metadata.tftest.hcl"))
    initialise(directory, ROOT / ".terraform/providers")
    print(terraform(directory, "test", "-no-color"))
    assert (directory / "calls").read_text() == "roll\n"
    (directory / "destruction.tftest.hcl").write_text(render("token-destruction.hcl"))
    terraform(directory, "test", "-no-color", "-filter=destruction.tftest.hcl",
              failure="lifecycle.prevent_destroy")
    print("Disabling PDC cannot destroy the secret.")


def provider_plans(directory, cache, server):
    # Keep real provider lifecycle decisions. Stub the network, secret and
    # independent plan-time inventory (exercised above) to avoid any remote reads.
    config = (ROOT / "grafana-cloud-pdc-rotation.tf").read_text()
    config = re.sub(r"(?ms)^  depends_on = \[\n.*?^  \]\n", "", config)
    config = config.replace("  depends_on = [aws_secretsmanager_secret_policy.gc_pdc_token]", "")
    config = config.replace("grafana_cloud_private_data_source_connect_network.account[each.key]", "local.network")
    config = config.replace("aws_secretsmanager_secret.gc_pdc_token[each.key].arn", json.dumps(MOCK_PDC_ARN))
    config = config.replace("data.aws_caller_identity.current.account_id", json.dumps(PLATFORM_ACCOUNT))
    handoff = (ROOT / "grafana-cloud-pdc-handoff.tf").read_text()
    (directory / "moves.tf").write_text(handoff[handoff.index("moved {"):])
    (directory / "main.tf").write_text(config + f"""
variable "deployed" {{ default = true }}
locals {{
  gc_pdc_accounts = {{ {ACCOUNT} = "{TENANT_ACCOUNT}" }}
  gc_accounts = {{ {ACCOUNT} = {{ pdc_agent_deployed = var.deployed }} }}
  gc_pdc_network_names = {{ {ACCOUNT} = "mojobservabilitydevelopment-{ACCOUNT}" }}
  network = {{ pdc_network_id = "raw-id", region = "prod-gb-south-1" }}
  tags = {{}}
}}
provider "grafana" {{
  alias = "cloud"
  cloud_access_policy_token = "synthetic"
  cloud_api_url = "http://127.0.0.1:1"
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
    initialise(directory, cache)
    (directory / "delivery.tftest.hcl").write_text("""
mock_provider "grafana" {
  alias = "cloud"
  mock_resource "grafana_cloud_access_policy_rotating_token" {
    defaults = { token = "synthetic-token-pdc", expires_at = "2027-03-11T10:00:00Z" }
  }
}
variables { deployed = false }
run "deliver" {}
run "unchanged" {}
""")
    server.secret_arn = MOCK_PDC_ARN
    server.writes = []
    thread = Thread(target=server.serve_forever)
    thread.start()
    try:
        terraform(directory, "test", "-no-color")
    finally:
        server.shutdown()
        thread.join()
    write, = server.writes
    assert write["SecretId"] == MOCK_PDC_ARN and write["SecretString"] == "synthetic-token-pdc"
    assert "VersionStages" not in write
    print("PDC delivery: one raw token, default staging, no rewrite on repeat.")

    def plan(resources):
        state = {"version": 4, "serial": 1, "resources": resources}
        (directory / "terraform.tfstate").write_text(json.dumps(state))
        output = terraform(directory, "plan", "-no-color", "-refresh=false", "-out=test.plan")
        assert "synthetic-token-" not in output
        return {c["address"]: c for c in json.loads(terraform(directory, "show", "-json", "test.plan"))["resource_changes"]}

    def actions(changes):
        return {key: c["change"]["actions"] for key, c in changes.items() if c["change"]["actions"] != ["no-op"]}

    module = 'module.grafana_pdc_token_rotator["this"]'
    chatbot = 'module.gc_pdc_failure_chatbot["this"]'
    role = dict(id=ROLE, name=ROLE, arn=f"{IAM}:role/{ROLE}", path="/", max_session_duration=3600,
                force_detach_policies=True, assume_role_policy=json.dumps({
                    "Version": "2012-10-17", "Statement": [{"Effect": "Allow", "Action": "sts:AssumeRole",
                                                           "Principal": {"Service": "lambda.amazonaws.com"}}]}))
    policy = dict(id=f"{IAM}:policy/{ROLE}", arn=f"{IAM}:policy/{ROLE}", name=ROLE, path="/",
                  description="Rotate central PDC secrets and assume only opted-in tenant restart roles",
                  policy=json.dumps({"Version": "2012-10-17", "Statement": [
                      {"Effect": "Allow", "Action": "secretsmanager:GetSecretValue", "Resource": MOCK_PDC_ARN}]}))
    attachment = dict(id="old", role=ROLE, policy_arn=policy["arn"])
    old = [
        resource("aws_iam_role", "lambda", AWS, {0: role}) | {"module": module},
        resource("aws_iam_role_policy_attachment", "additional_one", AWS, {0: attachment}) | {"module": module},
        resource("aws_iam_policy", "gc_pdc_rotator", AWS, {"this": policy}),
        resource("terraform_data", "gc_pdc_bootstrap", BUILTIN, {ACCOUNT: {"id": "old-marker"}}),
        resource("aws_lambda_function", "this", AWS, {0: {"id": ROLE, "function_name": ROLE}}) | {"module": module},
        resource("random_string", "this", 'provider["registry.terraform.io/hashicorp/random"]',
                 {None: {"id": "mockx", "result": "mockx", "length": 5, "upper": False, "special": False}},
                 schema=2) | {"module": chatbot},
        resource("aws_dynamodb_table", "gc_pdc_rotation_state", AWS, {"this": {
            "id": ROLE + "-state", "deletion_protection_enabled": True}}),
    ]
    for kind in ("aws_kms_key", "aws_kms_alias", "aws_secretsmanager_secret"):
        old.append(resource(kind, "gc_pdc_rotator_credential", AWS,
                            {k: {"id": k} for k in ("management-token", "stack-query-token")}))
    migration = plan(old)
    token = f'{ROTATING}.gc_pdc["{ACCOUNT}"]'
    version = f'aws_secretsmanager_secret_version.gc_pdc_token["{ACCOUNT}"]'
    marker = f'terraform_data.gc_pdc_refresh["{ACCOUNT}"]'
    bridge = ["aws_iam_role", "aws_iam_role_policy_attachment", "aws_iam_policy"]
    expected = {key: ["create"] for key in [token, version, marker]}
    expected[f"{module}.aws_lambda_function.this[0]"] = ["delete"]
    expected[f"{chatbot}.random_string.this"] = ["delete"]
    expected['aws_iam_role.gc_pdc_refresh[0]'] = ["update"]
    expected['aws_iam_policy.gc_pdc_refresh[0]'] = ["update"]
    expected[f'terraform_data.gc_pdc_bootstrap["{ACCOUNT}"]'] = ["forget"]
    expected['aws_dynamodb_table.gc_pdc_rotation_state["this"]'] = ["forget"]
    for kind in ("aws_kms_key", "aws_kms_alias", "aws_secretsmanager_secret"):
        for name in ("management-token", "stack-query-token"):
            expected[f'{kind}.gc_pdc_rotator_credential["{name}"]'] = ["forget"]
    assert actions(migration) == expected, actions(migration)
    current = []
    for kind in bridge:
        change = migration[f"{kind}.gc_pdc_refresh[0]"]
        assert "previous_address" in change
        # Populate the provider-computed attributes returned by IAM after update.
        attributes = change["change"]["after"].copy()
        if kind != "aws_iam_role_policy_attachment":
            attributes.update(tags={}, tags_all={})
        if kind == "aws_iam_role":
            attributes.update(managed_policy_arns=[policy["arn"]], inline_policy=[])
        current.append(resource(kind, "gc_pdc_refresh", AWS, {0: attributes}))
    trust, = json.loads(current[0]["instances"][0]["attributes"]["assume_role_policy"])["Statement"]
    assert trust["Principal"] == {"AWS": f"{IAM}:role/github-actions-apply"}
    grant, = json.loads(current[2]["instances"][0]["attributes"]["policy"])["Statement"]
    assert grant == {"Effect": "Allow", "Action": "sts:AssumeRole",
                     "Resource": "arn:aws:iam::*:role/grafana-pdc-agent-restarter",
                     "Condition": {"StringEquals": {"aws:ResourceAccount": [TENANT_ACCOUNT]}}}
    print("Migration: move role, attachment and policy in place; remove Lambda; retain journal, secrets and keys.")

    settings = migration[token]["change"]["after"]
    assert settings["expire_after"] == "1440h" and settings["early_rotation_window"] == "720h"
    assert not settings["delete_on_destroy"] and settings["access_policy_id"] == "raw-id"
    for days in (31, 29):
        expiry = datetime.now(timezone.utc).replace(microsecond=0) + timedelta(days=days)
        name = f'{settings["name_prefix"]}-{int(expiry.timestamp())}'
        attrs = settings | dict(id=f"prod-gb-south-1:{name}", name=name, display_name=name,
                                expires_at=expiry.isoformat(), token="synthetic-token-old", ready_for_rotation=False)
        published = dict(id=f"{MOCK_PDC_ARN}|current", secret_id=MOCK_PDC_ARN,
                         secret_arn=MOCK_PDC_ARN, version_id="current",
                         region="eu-west-2", version_stages=["AWSCURRENT"], has_secret_string_wo=True,
                         secret_string_wo_version=int(expiry.strftime("%Y%m%d%H%M%S")))
        renewed = current + [
            resource(ROTATING, "gc_pdc", GRAFANA, {ACCOUNT: attrs}),
            resource("aws_secretsmanager_secret_version", "gc_pdc_token", AWS, {ACCOUNT: published}),
            resource("terraform_data", "gc_pdc_refresh", BUILTIN, {ACCOUNT: {
                "id": "rolled", "triggers_replace": {"value": "current", "type": "string"}}}),
        ]
        changes = plan(renewed)
        expected = {} if days == 31 else {k: ["delete", "create"] for k in [token, version, marker]}
        assert actions(changes) == expected, actions(changes)
        if days == 31:
            renewed[-1]["instances"][0]["status"] = "tainted"
            assert actions(plan(renewed)) == {marker: ["delete", "create"]}
    print("Renewal: no changes at 31 days; replace only signing token, version and rollout marker at 29 days.")


def refresh_failures():
    helper = runpy.run_path(str(HELPER))
    refresh = helper["refresh"]
    denied = subprocess.CompletedProcess([], 254, stderr=b"AccessDenied")
    ok = subprocess.CompletedProcess([], 0, stdout=b"{}")
    with patch("subprocess.run", side_effect=[denied, ok, denied]) as invoke, patch("time.sleep"):
        helper["aws"]({}, "sts", "assume-role")
        try:
            helper["aws"]({}, "ecs", "update-service")
        except SystemExit as error:
            assert "update-service failed" in str(error)
        else:
            raise AssertionError("A rejected deployment must fail the apply")
        assert invoke.call_count == 3 and invoke.call_args.kwargs["env"]["AWS_MAX_ATTEMPTS"] == "1"
    service = dict(serviceArn="expected", desiredCount=2, runningCount=2, pendingCount=0,
                   status="ACTIVE", deploymentController={"type": "ECS"},
                   deployments=[dict(id="old", status="PRIMARY", rolloutState="COMPLETED")])
    replacement = service | {"deployments": [dict(id="new", status="PRIMARY", rolloutState="IN_PROGRESS")]}
    old = {"services": [service]}
    updated = {"service": replacement}
    for responses, message in [
        ([{"services": [], "failures": [{"reason": "MISSING"}]}], "expected exactly"),
        ([{"services": [replacement]}], "existing deployment"),
        ([old, {"service": service}], "no confirmed"),
        ([old, updated, old], "superseded"),
        ([old, updated, {"services": [replacement]}], "timed out"),
    ]:
        with patch.dict(refresh.__globals__, aws=Mock(side_effect=responses)), \
                patch("time.sleep"), patch("time.monotonic", side_effect=[0, 1, 601]):
            try:
                refresh({}, "expected")
            except SystemExit as error:
                assert message in str(error), error
            else:
                raise AssertionError(message)
    print("Unhealthy, absent, stale, superseded and timed-out deployments fail closed.")


if __name__ == "__main__":
    refresh_failures()
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        mocked(directory)
        real = directory / "provider-plans"
        real.mkdir()
        with ThreadingHTTPServer(("127.0.0.1", 0), SecretsManager) as server:
            provider_plans(real, directory / ".terraform/providers", server)
