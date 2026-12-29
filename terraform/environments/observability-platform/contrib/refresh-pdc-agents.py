"""Roll the tenant-owned PDC service after Terraform publishes a new signing token."""

import json
import os
import re
import subprocess
import time


SERVICE = "grafana-pdc-agent"
REGION = "eu-west-2"


def aws(env, *args):
    # Never relay CLI output or session credentials. A lost UpdateService
    # response is ambiguous, so do not let the CLI repeat the deployment.
    if args[1] == "update-service":
        env = env | {"AWS_MAX_ATTEMPTS": "1"}
    # The trust and permissions can take a few seconds to propagate after handoff.
    for delay in (0, 5, 15, 30):
        if delay:
            time.sleep(delay)
        result = subprocess.run(
            ["aws", *args, "--region", REGION, "--output", "json"],
            env=env, capture_output=True, timeout=45, check=False,
        )
        if not result.returncode:
            return json.loads(result.stdout)
        if args[1] != "assume-role" or b"AccessDenied" not in result.stderr:
            break
    raise SystemExit(f"PDC refresh: {args[1]} failed. Check role trust and deployment status before retrying.")


def assume(env, role):
    credentials = aws(env, "sts", "assume-role", "--role-arn", role,
                      "--role-session-name", "pdc-agent-refresh", "--duration-seconds", "900")["Credentials"]
    return env | {
        "AWS_ACCESS_KEY_ID": credentials["AccessKeyId"],
        "AWS_SECRET_ACCESS_KEY": credentials["SecretAccessKey"],
        "AWS_SESSION_TOKEN": credentials["SessionToken"],
    }


def describe(env, arn):
    result = aws(env, "ecs", "describe-services", "--cluster", SERVICE, "--services", SERVICE)
    services = result["services"]
    if result.get("failures") or len(services) != 1 or services[0]["serviceArn"] != arn:
        raise SystemExit("PDC refresh: expected exactly the configured tenant agent service.")
    service = services[0]
    if service["status"] != "ACTIVE" or service["desiredCount"] < 1 or service["deploymentController"]["type"] != "ECS":
        raise SystemExit("PDC refresh: expected an active ECS rolling service with agents.")
    return service


def stable(service):
    return (len(service["deployments"]) == 1 and service["deployments"][0]["status"] == "PRIMARY"
            and service["deployments"][0]["rolloutState"] == "COMPLETED"
            and service["runningCount"] == service["desiredCount"] and service["pendingCount"] == 0)


def refresh(env, arn):
    before = describe(env, arn)
    if not stable(before):
        raise SystemExit("PDC refresh: reconcile the existing deployment before retrying.")

    updated = aws(env, "ecs", "update-service", "--cluster", SERVICE, "--service", SERVICE,
                  "--force-new-deployment")["service"]
    primary = [d["id"] for d in updated["deployments"] if d["status"] == "PRIMARY"]
    if updated["serviceArn"] != arn or len(primary) != 1 or primary[0] == before["deployments"][0]["id"]:
        raise SystemExit("PDC refresh: no confirmed new primary deployment; reconcile before retrying.")

    deadline = time.monotonic() + 600
    while time.monotonic() < deadline:
        time.sleep(15)
        service = describe(env, arn)
        deployments = [d for d in service["deployments"] if d["id"] == primary[0]]
        if (len(deployments) != 1 or deployments[0]["status"] != "PRIMARY"
                or deployments[0]["rolloutState"] == "FAILED" or service["desiredCount"] != before["desiredCount"]):
            raise SystemExit("PDC refresh: deployment failed or was superseded. Check ECS and Grafana connectivity.")
        if stable(service):
            return
    raise SystemExit("PDC refresh: rollout timed out. Check ECS and Grafana connectivity before retrying.")


def main():
    bridge = os.environ["PDC_OP_ROLE"]
    tenant = os.environ["PDC_TENANT_ROLE"]
    match = re.fullmatch(r"arn:aws:iam::(\d{12}):role/grafana-pdc-agent-restarter", tenant)
    if not match or not re.fullmatch(r"arn:aws:iam::\d{12}:role/grafana-pdc-token-rotator", bridge):
        raise SystemExit("PDC refresh: invalid role ARN.")
    env = os.environ | {
        "AWS_CONFIG_FILE": os.devnull, "AWS_SHARED_CREDENTIALS_FILE": os.devnull,
        "AWS_PAGER": "", "AWS_RETRY_MODE": "standard", "AWS_IGNORE_CONFIGURED_ENDPOINT_URLS": "true",
    }
    session = assume(assume(env, bridge), tenant)
    refresh(session, f"arn:aws:ecs:{REGION}:{match[1]}:service/{SERVICE}/{SERVICE}")


if __name__ == "__main__":
    main()
