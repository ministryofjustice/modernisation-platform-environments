import importlib.util
import json
from pathlib import Path
import sys
import types
from unittest import mock

import pytest


LAMBDA_PATH = (
    Path(__file__).parents[1]
    / "lambda"
    / "cloudwatch_alarm_slack_integration"
    / "lambda_function.py"
)
SPEC = importlib.util.spec_from_file_location("ccms_pui_lambda_function", LAMBDA_PATH)
lambda_function = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = lambda_function

botocore = types.ModuleType("botocore")
botocore_exceptions = types.ModuleType("botocore.exceptions")
botocore_exceptions.ClientError = type("ClientError", (Exception,), {})
botocore.exceptions = botocore_exceptions
mypy_boto3_secretsmanager = types.ModuleType("mypy_boto3_secretsmanager")
mypy_boto3_secretsmanager.SecretsManagerClient = object
dependency_stubs = {
    "boto3": types.ModuleType("boto3"),
    "botocore": botocore,
    "botocore.exceptions": botocore_exceptions,
    "mypy_boto3_secretsmanager": mypy_boto3_secretsmanager,
    "pycurl": types.ModuleType("pycurl"),
}
with mock.patch.object(sys, "dont_write_bytecode", True), mock.patch.dict(
    sys.modules, dependency_stubs
):
    SPEC.loader.exec_module(lambda_function)


SECRETS = {
    "slack_channel_webhook": "https://hooks.test/general",
    "slack_channel_webhook_guardduty": "https://hooks.test/guardduty",
    "slack_channel_webhook_s3": "https://hooks.test/s3",
}


class FakeContext:
    function_name = "test-cloudwatch-slack"


def inspector_event(severity="CRITICAL", status="ACTIVE"):
    return {
        "source": "aws.inspector2",
        "detail-type": "Inspector2 Finding",
        "time": "2026-12-18T07:30:00Z",
        "region": "eu-west-2",
        "account": "111122223333",
        "detail": {
            "findingArn": "arn:aws:inspector2:eu-west-2:111122223333:finding/example",
            "awsAccountId": "111122223333",
            "title": "Example critical vulnerability",
            "description": "Example finding description",
            "severity": severity,
            "status": status,
            "type": "PACKAGE_VULNERABILITY",
            "region": "eu-west-2",
            "lastObservedAt": "2026-12-18T07:30:00Z",
            "resources": [
                {
                    "type": "AWS_EC2_INSTANCE",
                    "id": "i-0123456789",
                }
            ],
        },
    }


def sns_event(message):
    return {
        "Records": [
            {
                "Sns": {
                    "Type": "Notification",
                    "Timestamp": "2026-12-18T07:30:00.000Z",
                    "Message": json.dumps(message),
                }
            }
        ]
    }


@pytest.fixture
def invoke(monkeypatch):
    monkeypatch.setenv("SECRET_NAME", "test-secret")

    secrets_manager = mock.Mock()
    secrets_manager.get_credentials.return_value = SECRETS
    slack = mock.Mock(return_value=True)

    def _invoke(event, enabled):
        monkeypatch.setenv(
            "INSPECTOR_ALERTS_ENABLED",
            "true" if enabled else "false",
        )
        with mock.patch.object(
            lambda_function,
            "SecretsManager",
            return_value=secrets_manager,
        ), mock.patch.object(
            lambda_function.NotificationService,
            "send_notification",
            slack,
        ):
            response = lambda_function.lambda_handler(event, FakeContext())
        return response

    return _invoke, slack


def test_active_critical_inspector_finding_uses_general_webhook(invoke):
    _invoke, slack = invoke

    response = _invoke(inspector_event(), enabled=True)

    assert response["statusCode"] == 200
    slack.assert_called_once()
    args = slack.call_args.args
    assert args[0] == "Amazon Inspector Finding Notification"
    assert args[3] == "Inspector Finding"
    assert args[4] is True


@pytest.mark.parametrize(
    ("severity", "status"),
    [
        ("HIGH", "ACTIVE"),
        ("MEDIUM", "ACTIVE"),
        ("CRITICAL", "CLOSED"),
    ],
)
def test_inspector_finding_filters_non_critical_or_closed(
    invoke,
    severity,
    status,
):
    _invoke, slack = invoke

    response = _invoke(
        inspector_event(severity=severity, status=status),
        enabled=True,
    )

    assert response["statusCode"] == 200
    slack.assert_not_called()


def test_inspector_alert_flag_disabled_sends_nothing(invoke):
    _invoke, slack = invoke

    response = _invoke(inspector_event(), enabled=False)

    assert response["statusCode"] == 200
    slack.assert_not_called()


def test_existing_cloudwatch_alarm_path_is_preserved(invoke):
    _invoke, slack = invoke
    alarm = {
        "AlarmName": "test-cpu-alarm",
        "AlarmArn": "arn:aws:cloudwatch:eu-west-2:111122223333:alarm:test-cpu-alarm",
        "Region": "eu-west-2",
        "NewStateValue": "ALARM",
        "NewStateReason": "CPU threshold exceeded",
        "AlarmDescription": "Test alarm",
        "Trigger": {
            "Namespace": "AWS/EC2",
            "MetricName": "CPUUtilization",
            "Dimensions": [
                {"name": "InstanceId", "value": "i-0123456789"}
            ],
        },
    }

    response = _invoke(sns_event(alarm), enabled=False)

    assert response["statusCode"] == 200
    slack.assert_called_once()
    args = slack.call_args.args
    assert args[0] == "CloudWatch Alarm Notification"
    assert args[3] == "CloudWatch Alarm"
