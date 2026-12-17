"""Exercise the real Alloy bootstrap with disposable Terraform state and offline AWS/Grafana stubs."""

from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import tempfile
from unittest.mock import patch
import zipfile


ROOT = Path(__file__).resolve().parents[1]
ACCOUNT = "000000000001"
PREFIX = f"arn:aws:secretsmanager:eu-west-2:{ACCOUNT}:secret:grafana-cloud/"
SOURCE = PREFIX + "terraform-access-policy-token-ABC123"
TARGET = PREFIX + "ingest/container-platform-octo-nonlive-DEF456"
KEY = f"arn:aws:kms:eu-west-2:{ACCOUNT}:key/example"
MANAGEMENT = "synthetic-management-credential"
ISSUED = "synthetic-alloy-credential"


def check_redacted(content):
    if any(value.encode() in content for value in (MANAGEMENT, ISSUED)):
        raise AssertionError("A synthetic credential escaped the bootstrap.")


def fake_apply():
    """Run inside local-exec. Persist only non-secret evidence across attempts."""
    case = os.environ["TEST_CASE"]
    claim = Path("claim")
    current = Path("current")

    def record(event):
        with Path("events").open("a") as log:
            print(event, file=log)

    def aws(args, *, env, input, **kwargs):
        check_redacted(repr((args, env)).encode())
        service, operation = args[1:3]
        record(operation)

        def option(name):
            return args[args.index(name) + 1]

        def reply(data, code=0):
            return subprocess.CompletedProcess(args, code, json.dumps(data).encode(), ISSUED.encode())

        if service == "sts" and operation == "assume-role":
            assert option("--role-arn") == f"arn:aws:iam::{ACCOUNT}:role/MemberInfrastructureAccess"
            policy = json.loads(option("--policy"))
            assert policy["Statement"][-1]["Condition"] == {"StringEquals": {"ssm:Overwrite": "false"}}
            assert {s["Resource"] for s in policy["Statement"]} == {
                SOURCE, TARGET, KEY, f"arn:aws:ssm:eu-west-2:{ACCOUNT}:parameter/grafana-cloud/ingest/container-platform-octo-nonlive/bootstrap",
            }
            return reply({"Credentials": {"AccessKeyId": "member", "SecretAccessKey": "test", "SessionToken": "test"}})
        assert env["AWS_ACCESS_KEY_ID"] == "member"
        if service == "ssm" and operation == "put-parameter":
            assert "--no-overwrite" in args and "--overwrite" not in args
            if claim.exists():
                return reply({}, 254)
            claim.write_text(option("--value"))
            return reply({"Version": 1})
        assert service == "secretsmanager"
        if operation == "get-secret-value":
            assert option("--secret-id") == SOURCE
            return reply({"SecretString": MANAGEMENT})
        assert option("--secret-id") == TARGET
        if operation == "list-secret-version-ids":
            assert "--include-deprecated" in args
            if case == "unclear":
                return reply({"Versions": [{"VersionStages": []}]})
            if case == "race" and current.exists():
                return reply({"Versions": [{"VersionStages": ["AWSCURRENT"]}, {"VersionStages": ["ALLOY_BOOTSTRAP"]}]})
            return reply({"Versions": [{"VersionStages": ["AWSCURRENT"]}] if current.exists() else []})
        if operation == "put-secret-value":
            assert option("--secret-string") == "file:///dev/stdin" and input == ISSUED.encode()
            assert option("--client-request-token") == claim.read_text()
            assert option("--version-stages") == "ALLOY_BOOTSTRAP"
            if case == "write-failed":
                return reply({"error": ISSUED}, 254)
            record("raw-value-accepted")
            stages = ["ALLOY_BOOTSTRAP"]
            if case == "auto-current":
                stages.append("AWSCURRENT")
                current.write_text(claim.read_text())
            return reply({"VersionStages": stages, "VersionId": claim.read_text()})
        assert operation == "update-secret-version-stage"
        if option("--version-stage") == "AWSCURRENT":
            assert "--remove-from-version-id" not in args
            assert option("--move-to-version-id") == claim.read_text()
            if case == "race":
                current.write_text("another-writer")
                return reply({}, 254)
            current.write_text(claim.read_text())
        else:
            assert option("--version-stage") == "ALLOY_BOOTSTRAP"
            assert option("--remove-from-version-id") == current.read_text()
        return reply({})

    def post(method, path, body, headers):
        record("POST")
        assert claim.exists() and method == "POST" and path == "/api/v1/tokens?region=prod-gb-south-1"
        assert headers["Authorization"] == f"Bearer {MANAGEMENT}"
        request = json.loads(body)
        assert request["name"] == "container-platform-octo-nonlive-alloy-bootstrap"
        assert request["accessPolicyId"] == "policy-uuid"
        remaining = datetime.fromisoformat(request["expiresAt"]) - datetime.now(timezone.utc)
        assert timedelta(days=29) < remaining <= timedelta(days=30)
        if case == "lost-response":
            raise TimeoutError(ISSUED)
        response.read.return_value = json.dumps(request | {"token": ISSUED}).encode()

    with patch("subprocess.run", side_effect=aws), patch("http.client.HTTPSConnection") as https:
        connection = https.return_value
        connection.request.side_effect = post
        response = connection.getresponse.return_value
        response.status = 403 if case == "denied" else 200
        runpy.run_path(str(ROOT / "contrib/bootstrap-cp3-ingest.py"), run_name="__main__")


def fixture(directory):
    # Keep the production gate and local-exec verbatim; substitute provider attributes only.
    source = (ROOT / "grafana-cloud-cp3-ingest.tf").read_text()
    gate = re.search(r"gc_ingest_enabled\s*=.*", source)[0]
    trigger = source[source.index('resource "terraform_data" "cp3_ingest_bootstrap"'):]
    for reference, value in {
        "grafana_cloud_access_policy.cp3_ingest[0].policy_id": "policy-uuid",
        "grafana_cloud_access_policy.cp3_ingest[0].region": "prod-gb-south-1",
        "aws_secretsmanager_secret.cp3_ingest[0].arn": TARGET,
        "aws_kms_key.cp3_ingest[0].arn": KEY,
        "aws_secretsmanager_secret.grafana_cloud_access_policy_token.arn": SOURCE,
    }.items():
        trigger = trigger.replace(reference, json.dumps(value))
    trigger = trigger.replace("depends_on = [aws_secretsmanager_secret_policy.cp3_ingest]", "")
    (directory / "main.tf").write_text('locals {\n  environment = terraform.workspace\n  ' + gate + '\n}\n' + trigger)
    (directory / "contrib").mkdir()
    (directory / "contrib/bootstrap-cp3-ingest.py").write_text(
        f"import runpy\nrunpy.run_path({str(Path(__file__).resolve())!r})['fake_apply']()\n"
    )


def test(case):
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        fixture(directory)
        events = directory / "events"
        events.touch()

        def terraform(*args, fail=False):
            env = {"PATH": os.environ["PATH"], "HOME": tmp, "TEST_CASE": case, "TF_INPUT": "0"}
            result = subprocess.run(["terraform", *args], cwd=directory, env=env, capture_output=True)
            check_redacted(result.stdout + result.stderr)
            if (result.returncode != 0) != fail:
                raise AssertionError((case, args, result.stdout, result.stderr))
            for state in directory.rglob("terraform.tfstate*"):
                if state.is_file():
                    check_redacted(state.read_bytes())
            return result.stdout

        terraform("init", "-backend=false")
        terraform("workspace", "new", "development")
        terraform("plan", "-detailed-exitcode")
        terraform("workspace", "new", "production")
        terraform("plan", "-out=pilot.plan")
        with zipfile.ZipFile(directory / "pilot.plan") as plan:
            for item in plan.namelist():
                check_redacted(plan.read(item))
        plan = json.loads(terraform("show", "-json", "pilot.plan"))
        change, = plan["resource_changes"]
        assert change["address"] == "terraform_data.cp3_ingest_bootstrap[0]"
        assert not events.read_text()
        success = case in ("success", "auto-current")
        terraform("apply", "pilot.plan", fail=not success)
        before = events.read_text()
        if success:
            assert before.count("raw-value-accepted") == 1
            assert (directory / "current").read_text() == (directory / "claim").read_text()
            terraform("plan", "-detailed-exitcode")
            terraform("apply", "-auto-approve")
            assert events.read_text() == before
            terraform("apply", "-auto-approve", "-replace=terraform_data.cp3_ingest_bootstrap[0]")
            assert events.read_text()[len(before):].splitlines() == ["assume-role", "list-secret-version-ids"]
        elif case == "race":
            terraform("apply", "-auto-approve", fail=True)
            assert (directory / "current").read_text() == "another-writer"
        else:
            terraform("apply", "-auto-approve", fail=True)
            assert not (directory / "current").exists()
        assert events.read_text().count("POST") == (0 if case == "unclear" else 1)
        print(f"{case}: no unintended issuance, overwrite or credential exposure")


if __name__ == "__main__":
    for scenario in ("success", "auto-current", "unclear", "denied", "lost-response", "write-failed", "race"):
        test(scenario)
