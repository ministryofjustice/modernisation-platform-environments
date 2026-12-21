"""Exercise the CP3 bootstraps with disposable Terraform state and offline AWS/Grafana stubs."""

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
STACK_AUTH = "synthetic-stack-credential"
READER = "synthetic-loki-reader-credential"
READERS = {
    "cp3-logs": ("loki", "123", "https://logs.example.invalid"),
    "cp3-metrics": ("prometheus", "456", "https://metrics.example.invalid/api/prom"),
    "cp3-traces": ("tempo", "321", "https://traces.example.invalid/tempo"),
}


def check_redacted(content):
    if any(value.encode() in content for value in (MANAGEMENT, ISSUED, STACK_AUTH, READER)):
        raise AssertionError("A synthetic credential escaped the bootstrap.")


def fake_apply():
    """Run inside local-exec. Persist only non-secret evidence across attempts."""
    case = os.environ["TEST_CASE"]
    reader = case.startswith("reader-")
    uid = os.environ["TEST_SOURCE"]
    if reader:
        kind, user, url = READERS[uid]
        marker = f"/grafana-cloud/{kind}/{uid}/bootstrap"
    else:
        marker = "/grafana-cloud/ingest/container-platform-octo-nonlive/bootstrap"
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
            resources = {SOURCE, f"arn:aws:ssm:eu-west-2:{ACCOUNT}:parameter{marker}"}
            assert {s["Resource"] for s in policy["Statement"]} == (resources if reader else resources | {TARGET, KEY})
            return reply({"Credentials": {"AccessKeyId": "member", "SecretAccessKey": "test", "SessionToken": "test"}})
        assert env["AWS_ACCESS_KEY_ID"] == "member"
        if service == "ssm" and operation == "put-parameter":
            assert option("--name") == marker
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

    def request(method, path, body, headers):
        check_redacted(repr(os.environ).encode())
        host = https.call_args.args[0]
        if method in ("GET", "PUT"):
            assert reader and host == "mojobservabilityproduction.grafana.net"
            assert path == f"/api/datasources/uid/{uid}" and headers["Authorization"] == f"Bearer {STACK_AUTH}"
            record(method)
            source = dict(uid=uid, name=uid, type=kind, access="proxy", basicAuth=True,
                          basicAuthUser=user, url=url, readOnly=False, version=7, secureJsonFields={})
            if method == "GET":
                if case == "reader-unsafe":
                    source["url"] = "https://wrong.example.invalid"
                if case == "reader-redirect":
                    response.status = 302
                if current.exists():
                    source["secureJsonFields"]["basicAuthPassword"] = True
                response.read.return_value = json.dumps(source).encode()
                return
            update = json.loads(body)
            assert claim.read_text() == headers["X-Request-Id"] and not current.exists()
            assert update["uid"] == uid and update["type"] == kind and update["version"] == 7
            assert update["url"] == url and update["basicAuthUser"] == user
            assert update["secureJsonData"] == {"basicAuthPassword": READER}
            if case == "reader-race":
                current.write_text("another-writer")
                response.status = 409
                response.read.return_value = READER.encode()
                return
            if case == "reader-put-lost":
                raise TimeoutError(READER)
            current.write_text(claim.read_text())
            source["secureJsonFields"]["basicAuthPassword"] = True
            response.read.return_value = json.dumps({"datasource": source}).encode()
            return
        record("POST")
        assert host == "grafana.com"
        assert claim.exists() and method == "POST" and path == "/api/v1/tokens?region=prod-gb-south-1"
        assert headers["Authorization"] == f"Bearer {MANAGEMENT}"
        request = json.loads(body)
        assert request["name"] == (f"mojobservabilityproduction-{uid}-bootstrap" if reader else "container-platform-octo-nonlive-alloy-bootstrap")
        assert request["accessPolicyId"] == "policy-uuid"
        remaining = datetime.fromisoformat(request["expiresAt"]) - datetime.now(timezone.utc)
        assert timedelta(days=29) < remaining <= timedelta(days=30)
        if case in ("lost-response", "reader-post-lost"):
            raise TimeoutError(READER if reader else ISSUED)
        response.read.return_value = json.dumps(request | {"token": READER if reader else ISSUED}).encode()

    with patch("subprocess.run", side_effect=aws), patch("http.client.HTTPSConnection") as https:
        connection = https.return_value
        connection.request.side_effect = request
        response = connection.getresponse.return_value
        response.status = 403 if case == "denied" else 200
        runpy.run_path(str(ROOT / "contrib/bootstrap-cp3-grafana.py"), run_name="__main__")


def fixture(directory, uid):
    # Keep the production gate and local-exec verbatim; substitute provider attributes only.
    if uid:
        _, user, url = READERS[uid]
        gate = re.search(r"gc_cp3_enabled\s*=.*", (ROOT / "grafana-cloud-cp3-access.tf").read_text())[0]
        gate += f'\n  gc_cp3_sources = local.gc_cp3_enabled ? {{ "{uid}" = {{}} }} : {{}}'
        trigger = (ROOT / "grafana-cloud-cp3-readers.tf").read_text().split("  depends_on =")[0] + "}\n"
        (directory / "stack-auth").write_text(STACK_AUTH)
        trigger = trigger.replace("grafana_cloud_stack_service_account_token.terraform.key", 'sensitive(file("stack-auth"))')
        trigger = trigger.replace("grafana_data_source.cp3[each.key].basic_auth_username", json.dumps(user))
        trigger = trigger.replace("grafana_data_source.cp3[each.key].url", json.dumps(url))
    else:
        source = (ROOT / "grafana-cloud-cp3-ingest.tf").read_text()
        gate = re.search(r"gc_ingest_enabled\s*=.*", source)[0]
        trigger = source[source.index('resource "terraform_data" "cp3_ingest_bootstrap"'):]
    for reference, value in {
        "grafana_cloud_access_policy.cp3_ingest[0].policy_id": "policy-uuid",
        "grafana_cloud_access_policy.cp3_ingest[0].region": "prod-gb-south-1",
        "aws_secretsmanager_secret.cp3_ingest[0].arn": TARGET,
        "aws_kms_key.cp3_ingest[0].arn": KEY,
        "aws_secretsmanager_secret.grafana_cloud_access_policy_token.arn": SOURCE,
        "grafana_cloud_access_policy.cp3_read[each.key].policy_id": "policy-uuid",
        "grafana_cloud_access_policy.cp3_read[each.key].region": "prod-gb-south-1",
    }.items():
        trigger = trigger.replace(reference, json.dumps(value))
    trigger = trigger.replace("depends_on = [aws_secretsmanager_secret_policy.cp3_ingest]", "")
    (directory / "main.tf").write_text('locals {\n  environment = terraform.workspace\n  ' + gate + '\n}\n' + trigger)
    (directory / "contrib").mkdir()
    (directory / "contrib/bootstrap-cp3-grafana.py").write_text(
        f"import runpy\nrunpy.run_path({str(Path(__file__).resolve())!r})['fake_apply']()\n"
    )


def test(case, uid=""):
    with tempfile.TemporaryDirectory() as tmp:
        directory = Path(tmp)
        reader = bool(uid)
        fixture(directory, uid)
        events = directory / "events"
        events.touch()

        def terraform(*args, fail=False):
            env = {"PATH": os.environ["PATH"], "HOME": tmp, "TEST_CASE": case, "TEST_SOURCE": uid, "TF_INPUT": "0"}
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
        address = f'terraform_data.gc_cp3_reader["{uid}"]' if reader else "terraform_data.cp3_ingest_bootstrap[0]"
        assert change["address"] == address
        assert not events.read_text()
        success = case in ("success", "auto-current", "reader-success")
        terraform("apply", "pilot.plan", fail=not success)
        before = events.read_text()
        if success:
            assert before.count("PUT" if reader else "raw-value-accepted") == 1
            assert (directory / "current").read_text() == (directory / "claim").read_text()
            terraform("plan", "-detailed-exitcode")
            terraform("apply", "-auto-approve")
            assert events.read_text() == before
            terraform("apply", "-auto-approve", f"-replace={address}")
            expected = ["GET"] if reader else ["assume-role", "list-secret-version-ids"]
            assert events.read_text()[len(before):].splitlines() == expected
        elif case in ("race", "reader-race"):
            terraform("apply", "-auto-approve", fail=not reader)
            assert (directory / "current").read_text() == "another-writer"
        else:
            terraform("apply", "-auto-approve", fail=True)
            assert not (directory / "current").exists()
        assert events.read_text().count("POST") == (0 if case in ("unclear", "reader-unsafe", "reader-redirect") else 1)
        print(f"{uid or 'ingest'} {case}: no unintended issuance, overwrite or credential exposure")


if __name__ == "__main__":
    for scenario in ("success", "auto-current", "unclear", "denied", "lost-response", "write-failed", "race"):
        test(scenario)
    for source in READERS:
        for scenario in ("reader-success", "reader-unsafe", "reader-redirect", "reader-post-lost", "reader-put-lost", "reader-race"):
            test(scenario, source)
