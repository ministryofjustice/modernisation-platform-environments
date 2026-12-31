#!/usr/bin/env python3
"""Accept only the runner -> OP -> tenant -> one forced deployment contract."""
import json
import os
from pathlib import Path
import sys

args = sys.argv[1:]
calls = Path(os.environ["PDC_CALLS"])
assert args[-4:] == ["--region", "eu-west-2", "--output", "json"]
args = args[:-4]
identity = os.environ.get("AWS_ACCESS_KEY_ID")
if args[:2] == ["sts", "assume-role"]:
    role = ("@MOCK_PLATFORM_ACCOUNT@:role/grafana-pdc-token-rotator" if identity is None
            else "@MOCK_TENANT_ACCOUNT@:role/grafana-pdc-agent-restarter")
    assert args[2:] == ["--role-arn", "arn:aws:iam::" + role, "--role-session-name", "pdc-agent-refresh",
                        "--duration-seconds", "900"]
    print(json.dumps({"Credentials": {"AccessKeyId": role, "SecretAccessKey": "synthetic", "SessionToken": "test"}}))
else:
    assert identity == "@MOCK_TENANT_ACCOUNT@:role/grafana-pdc-agent-restarter"
    service = "grafana-pdc-agent"
    assert args[:4] == ["ecs", args[1], "--cluster", service]
    if args[1] == "update-service":
        assert args[4:] == ["--service", service, "--force-new-deployment"]
        with calls.open("a") as record:
            record.write("roll\n")
    else:
        assert args[1] == "describe-services" and args[4:] == ["--services", service]
    result = {
        "serviceArn": f"arn:aws:ecs:eu-west-2:@MOCK_TENANT_ACCOUNT@:service/{service}/{service}",
        "status": "ACTIVE", "desiredCount": 2, "runningCount": 2, "pendingCount": 0,
        "deploymentController": {"type": "ECS"},
        "deployments": [{"status": "PRIMARY", "id": "new" if calls.exists() else "old", "rolloutState": "COMPLETED"}],
    }
    print(json.dumps({"service": result} if args[1] == "update-service" else {"services": [result]}))
