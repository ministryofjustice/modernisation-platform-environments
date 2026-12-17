"""Issue the first OCTO Alloy credential at apply time, never through Terraform state."""

from datetime import datetime, timedelta, timezone
from http.client import HTTPException, HTTPSConnection
import json
import os
import re
import subprocess
from uuid import uuid4


CLUSTER = "container-platform-octo-nonlive"
CLAIM = f"/grafana-cloud/ingest/{CLUSTER}/bootstrap"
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


def apply_session(account, source, target, key):
    # local-exec starts as github-actions-apply, not the AWS provider's assumed role.
    env = os.environ | {
        "AWS_CONFIG_FILE": os.devnull, "AWS_SHARED_CREDENTIALS_FILE": os.devnull,
        "AWS_PAGER": "", "AWS_MAX_ATTEMPTS": "1", "AWS_IGNORE_CONFIGURED_ENDPOINT_URLS": "true",
    }
    policy = {"Version": "2012-10-17", "Statement": [
        {"Effect": "Allow", "Action": "secretsmanager:GetSecretValue", "Resource": source},
        {"Effect": "Allow", "Resource": target, "Action": [
            "secretsmanager:ListSecretVersionIds", "secretsmanager:PutSecretValue",
            "secretsmanager:UpdateSecretVersionStage",
        ]},
        {"Effect": "Allow", "Action": ["kms:GenerateDataKey", "kms:Decrypt"], "Resource": key,
         "Condition": {"StringEquals": {"kms:ViaService": "secretsmanager.eu-west-2.amazonaws.com",
                                        "kms:EncryptionContext:SecretARN": target}}},
        {"Effect": "Allow", "Action": "ssm:PutParameter",
         "Resource": f"arn:aws:ssm:eu-west-2:{account}:parameter{CLAIM}",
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


def issue(management_token, policy_id, region, version):
    name = f"{CLUSTER}-alloy-bootstrap"
    expiry = datetime.now(timezone.utc) + timedelta(days=30)
    request = {"accessPolicyId": policy_id, "name": name, "expiresAt": expiry.isoformat(timespec="seconds")}
    # A single HTTPS request, with neither redirects nor retries after an ambiguous result.
    connection = HTTPSConnection("grafana.com", timeout=30)
    try:
        connection.request("POST", f"/api/v1/tokens?region={region}", json.dumps(request), {
            "Authorization": f"Bearer {management_token}", "Content-Type": "application/json",
            "X-Request-Id": version,
        })
        response = connection.getresponse()
        if response.status not in (200, 201):
            raise SystemExit(f"Alloy bootstrap: Grafana returned HTTP {response.status}; reconcile before retrying.")
        result = json.loads(response.read())
        if (not isinstance(result, dict) or result.get("accessPolicyId") != policy_id or result.get("name") != name
                or not isinstance(result.get("token"), str) or not result["token"].strip()):
            raise SystemExit("Alloy bootstrap: unexpected Grafana response; reconcile before retrying.")
        return result["token"].encode()
    except (HTTPException, OSError, ValueError):
        raise SystemExit("Alloy bootstrap: uncertain Grafana response; reconcile before retrying.") from None
    finally:
        connection.close()


def main():
    target = os.environ["INGEST_SECRET_ARN"]
    source = os.environ["TERRAFORM_SECRET_ARN"]
    policy_id = os.environ["INGEST_POLICY_ID"]
    region = os.environ["INGEST_REGION"]
    match = re.fullmatch(
        rf"arn:aws:secretsmanager:eu-west-2:(\d{{12}}):secret:grafana-cloud/ingest/{CLUSTER}-[A-Za-z0-9]{{6}}", target,
    )
    if not match or not policy_id or region != "prod-gb-south-1":
        raise SystemExit("Alloy bootstrap: unexpected target, policy or region.")
    env = apply_session(match[1], source, target, os.environ["INGEST_KEY_ARN"])
    versions = aws(env, "secretsmanager", "list-secret-version-ids", "--secret-id", target,
                   "--include-deprecated")["Versions"]
    if any(STAGE in item.get("VersionStages", []) for item in versions):
        raise SystemExit("Alloy bootstrap: unfinished staged version; reconcile before retrying.")
    if any("AWSCURRENT" in item.get("VersionStages", []) for item in versions):
        return
    if versions:
        raise SystemExit("Alloy bootstrap: versions exist without AWSCURRENT; reconcile before retrying.")

    management_token = aws(env, "secretsmanager", "get-secret-value", "--secret-id", source)["SecretString"]
    if not isinstance(management_token, str) or not management_token.strip():
        raise SystemExit("Alloy bootstrap: missing Grafana Cloud management credential.")
    version = str(uuid4())
    # The create-only claim survives a runner crash, including a lost Grafana response.
    aws(env, "ssm", "put-parameter", "--name", CLAIM, "--type", "String", "--value", version, "--no-overwrite")
    token = issue(management_token, policy_id, region, version)
    # A separate stage cannot displace a concurrently populated AWSCURRENT. Never pass RemoveFromVersionId
    # when promoting: Secrets Manager must reject the move if another version already owns AWSCURRENT.
    written = aws(env, "secretsmanager", "put-secret-value", "--secret-id", target,
                  "--client-request-token", version, "--version-stages", STAGE,
                  "--secret-string", "file:///dev/stdin", stdin=token)
    if written.get("VersionId") != version or STAGE not in written.get("VersionStages", []):
        raise SystemExit("Alloy bootstrap: unexpected secret version; reconcile before retrying.")
    if "AWSCURRENT" not in written["VersionStages"]:
        aws(env, "secretsmanager", "update-secret-version-stage", "--secret-id", target,
            "--version-stage", "AWSCURRENT", "--move-to-version-id", version)
    aws(env, "secretsmanager", "update-secret-version-stage", "--secret-id", target,
        "--version-stage", STAGE, "--remove-from-version-id", version)


if __name__ == "__main__":
    main()
