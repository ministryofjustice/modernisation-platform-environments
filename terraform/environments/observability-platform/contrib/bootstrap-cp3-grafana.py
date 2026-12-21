"""Issue the first CP3 writer or per-source reader at apply time, never through Terraform state."""

from datetime import datetime, timedelta, timezone
from http.client import HTTPException, HTTPSConnection
import json
import os
import re
import subprocess
import sys
from uuid import uuid4


CLUSTER = "container-platform-octo-nonlive"
CLAIM = f"/grafana-cloud/ingest/{CLUSTER}/bootstrap"
READERS = {"cp3-logs": "loki", "cp3-metrics": "prometheus", "cp3-traces": "tempo"}
STACK = "mojobservabilityproduction.grafana.net"
STAGE = "ALLOY_BOOTSTRAP"


def aws(env, service, operation, *args, stdin=None):
    # Never relay CLI diagnostics: even a parsing error can include request data.
    try:
        result = subprocess.run(
            ["aws", service, operation, *args, "--region", "eu-west-2", "--output", "json"],
            input=stdin, capture_output=True, env=env, timeout=60, check=False,
        )
        if result.returncode == 0:
            return json.loads(result.stdout)
    except (OSError, subprocess.TimeoutExpired, ValueError):
        raise SystemExit(f"Alloy bootstrap: {operation} failed or returned an invalid response.") from None
    raise SystemExit(f"Alloy bootstrap: {operation} failed; check the issuance marker before retrying.")


def apply_session(account, source, claim, extra_permissions):
    # local-exec starts as github-actions-apply, not the AWS provider's assumed role.
    env = os.environ | {
        "AWS_CONFIG_FILE": os.devnull, "AWS_SHARED_CREDENTIALS_FILE": os.devnull,
        "AWS_PAGER": "", "AWS_MAX_ATTEMPTS": "1", "AWS_IGNORE_CONFIGURED_ENDPOINT_URLS": "true",
    }
    policy = {"Version": "2012-10-17", "Statement": [
        {"Effect": "Allow", "Action": "secretsmanager:GetSecretValue", "Resource": source},
        *extra_permissions,
        {"Effect": "Allow", "Action": "ssm:PutParameter",
         "Resource": f"arn:aws:ssm:eu-west-2:{account}:parameter{claim}",
         "Condition": {"StringEquals": {"ssm:Overwrite": "false"}}},
    ]}
    credentials = aws(
        env, "sts", "assume-role", "--role-arn", f"arn:aws:iam::{account}:role/MemberInfrastructureAccess",
        "--role-session-name", "cp3-ingest-bootstrap", "--duration-seconds", "900",
        "--policy", json.dumps(policy),
    )["Credentials"]
    return env | {
        "AWS_ACCESS_KEY_ID": credentials["AccessKeyId"],
        "AWS_SECRET_ACCESS_KEY": credentials["SecretAccessKey"],
        "AWS_SESSION_TOKEN": credentials["SessionToken"],
    }


def request(host, method, path, auth, body=None, request_id=None):
    # Only fixed Grafana hosts. Never follow redirects, retry or print response bodies.
    connection = HTTPSConnection(host, timeout=30)
    try:
        headers = {"Authorization": f"Bearer {auth}", "Content-Type": "application/json"}
        if request_id:
            headers["X-Request-Id"] = request_id
        connection.request(method, path, json.dumps(body) if body else None, headers)
        response = connection.getresponse()
        if response.status != 200 and not (method == "POST" and response.status == 201):
            raise SystemExit(f"Grafana {method} returned HTTP {response.status}; reconcile before retrying.")
        result = json.loads(response.read())
        if not isinstance(result, dict):
            raise SystemExit(f"Grafana {method} returned invalid metadata; reconcile before retrying.")
        return result
    except (HTTPException, OSError, ValueError):
        raise SystemExit(f"Uncertain Grafana {method} response; reconcile before retrying.") from None
    finally:
        connection.close()


def issue(env, source, claim, name, policy_id):
    management = aws(env, "secretsmanager", "get-secret-value", "--secret-id", source)["SecretString"]
    if not isinstance(management, str) or not management.strip():
        raise SystemExit("Missing Grafana Cloud management credential.")
    version = str(uuid4())
    # The create-only claim survives a runner crash, including a lost Grafana response.
    aws(env, "ssm", "put-parameter", "--name", claim, "--type", "String", "--value", version, "--no-overwrite")
    expiry = datetime.now(timezone.utc) + timedelta(days=30)
    result = request("grafana.com", "POST", "/api/v1/tokens?region=prod-gb-south-1", management, {
        "accessPolicyId": policy_id, "name": name, "expiresAt": expiry.isoformat(timespec="seconds"),
    }, version)
    if (result.get("accessPolicyId") != policy_id or result.get("name") != name
            or not isinstance(result.get("token"), str) or not result["token"].strip()):
        raise SystemExit("Unexpected Grafana POST response; reconcile before retrying.")
    return version, result["token"]


def bootstrap_ingest():
    target = os.environ["INGEST_SECRET_ARN"]
    source = os.environ["TERRAFORM_SECRET_ARN"]
    policy_id = os.environ["INGEST_POLICY_ID"]
    region = os.environ["INGEST_REGION"]
    match = re.fullmatch(
        rf"arn:aws:secretsmanager:eu-west-2:(\d{{12}}):secret:grafana-cloud/ingest/{CLUSTER}-[A-Za-z0-9]{{6}}", target,
    )
    if not match or not policy_id or region != "prod-gb-south-1":
        raise SystemExit("Alloy bootstrap: unexpected target, policy or region.")
    env = apply_session(match[1], source, CLAIM, [
        {"Effect": "Allow", "Resource": target, "Action": [
            "secretsmanager:ListSecretVersionIds", "secretsmanager:PutSecretValue",
            "secretsmanager:UpdateSecretVersionStage",
        ]},
        {"Effect": "Allow", "Action": ["kms:GenerateDataKey", "kms:Decrypt"], "Resource": os.environ["INGEST_KEY_ARN"],
         "Condition": {"StringEquals": {"kms:ViaService": "secretsmanager.eu-west-2.amazonaws.com",
                                        "kms:EncryptionContext:SecretARN": target}}},
    ])
    versions = aws(env, "secretsmanager", "list-secret-version-ids", "--secret-id", target,
                   "--include-deprecated")["Versions"]
    if any(STAGE in item.get("VersionStages", []) for item in versions):
        raise SystemExit("Alloy bootstrap: unfinished staged version; reconcile before retrying.")
    if any("AWSCURRENT" in item.get("VersionStages", []) for item in versions):
        return
    if versions:
        raise SystemExit("Alloy bootstrap: versions exist without AWSCURRENT; reconcile before retrying.")

    version, token = issue(env, source, CLAIM, f"{CLUSTER}-alloy-bootstrap", policy_id)
    # A separate stage cannot displace a concurrently populated AWSCURRENT. Never pass RemoveFromVersionId
    # when promoting: Secrets Manager must reject the move if another version already owns AWSCURRENT.
    written = aws(env, "secretsmanager", "put-secret-value", "--secret-id", target,
                  "--client-request-token", version, "--version-stages", STAGE,
                  "--secret-string", "file:///dev/stdin", stdin=token.encode())
    if written.get("VersionId") != version or STAGE not in written.get("VersionStages", []):
        raise SystemExit("Alloy bootstrap: unexpected secret version; reconcile before retrying.")
    if "AWSCURRENT" not in written["VersionStages"]:
        aws(env, "secretsmanager", "update-secret-version-stage", "--secret-id", target,
            "--version-stage", "AWSCURRENT", "--move-to-version-id", version)
    aws(env, "secretsmanager", "update-secret-version-stage", "--secret-id", target,
        "--version-stage", STAGE, "--remove-from-version-id", version)


def bootstrap_reader():
    stack_auth = os.environ.pop("GRAFANA_STACK_AUTH")
    uid = os.environ["READER_UID"]
    source = os.environ["TERRAFORM_SECRET_ARN"]
    policy_id = os.environ["READER_POLICY_ID"]
    match = re.fullmatch(
        r"arn:aws:secretsmanager:eu-west-2:(\d{12}):secret:grafana-cloud/terraform-access-policy-token-[A-Za-z0-9]{6}",
        source,
    )
    if uid not in READERS or not match or not stack_auth or not policy_id or os.environ["READER_REGION"] != "prod-gb-south-1":
        raise SystemExit("CP3 reader bootstrap: unexpected source, management credential, policy or region.")

    kind = READERS[uid]
    path = f"/api/datasources/uid/{uid}"
    current = request(STACK, "GET", path, stack_auth)
    expected = {"uid": uid, "name": uid, "type": kind, "access": "proxy",
                "basicAuth": True, "basicAuthUser": os.environ["READER_USER"], "url": os.environ["READER_URL"]}
    version = current.get("version")
    fields = current.get("secureJsonFields")
    if (not expected.items() <= current.items() or current.get("readOnly") is not False
            or not isinstance(fields, dict) or type(version) is not int or version < 1):
        raise SystemExit(f"{uid} bootstrap: unsafe source metadata; check before issuing.")
    if fields.get("basicAuthPassword") is True:
        return
    if fields:
        raise SystemExit(f"{uid} bootstrap: unexpected secure fields; reconcile before issuing.")

    claim = f"/grafana-cloud/{kind}/{uid}/bootstrap"
    env = apply_session(match[1], source, claim, [])
    request_id, token = issue(env, source, claim, f"mojobservabilityproduction-{uid}-bootstrap", policy_id)
    # A stale version returns HTTP 409 instead of overwriting a concurrent edit.
    result = request(STACK, "PUT", path, stack_auth, expected | {
        "version": version, "jsonData": current.get("jsonData", {}), "secureJsonData": {"basicAuthPassword": token},
    }, request_id)
    updated = result.get("datasource")
    if (not isinstance(updated, dict) or updated.get("uid") != uid
            or not isinstance(updated.get("secureJsonFields"), dict)
            or updated["secureJsonFields"].get("basicAuthPassword") is not True):
        raise SystemExit(f"{uid} bootstrap: uncertain Grafana PUT result; reconcile before retrying.")


if __name__ == "__main__":
    if sys.argv[1:] == ["reader"]:
        bootstrap_reader()
    elif sys.argv[1:] == ["ingest"]:
        bootstrap_ingest()
    else:
        raise SystemExit("Expected ingest or reader.")
