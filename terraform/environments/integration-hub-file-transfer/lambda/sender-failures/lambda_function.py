"""Publish confirmed failures to the sender's authorised channel, without accessing files."""
import hashlib
import json
import os
import time
from datetime import datetime
from uuid import UUID

import boto3
from botocore.config import Config
from botocore.exceptions import ClientError
from dispatcher import find_dispatch_secret, parse_dispatch_configuration


RETENTION = 14 * 86400
SUPPORT_CHANNEL = "https://slack.com/app_redirect?team=T02DYEB3A&channel=ask-integration-hub"
SNS_THROTTLES = {"Throttled", "Throttling", "ThrottlingException", "TooManyRequestsException", "KMSThrottling"}


def sender_topic(file_id, correlation_id, key, *, parameters, ssm, workflow, secrets, secret_prefix,
                 incoming_bucket, now):
    parameter_name = parameters.get(key.partition("/")[0])
    if parameter_name is None:
        return None
    parameter = ssm.get_parameter(Name=parameter_name)["Parameter"]
    routes = json.loads(parameter["Value"])
    prefix = max((p for p in routes if key.startswith(p)), key=len, default=None)
    if prefix is None or routes[prefix] is None:
        return None
    target = routes[prefix]
    secret = find_dispatch_secret(secrets, secret_prefix, key)
    if secret is None:
        return None
    configuration = parse_dispatch_configuration(secret, for_sender_failures=True)
    slack_recipient = configuration.notifications.get("slack")
    if configuration.secret_arn != target["secret"] or slack_recipient is None:
        return None
    if slack_recipient != target["recipient"]:
        raise ValueError("Slack recipient does not match the authorised route destination")

    receipt = workflow.get_item(
        Key={"concurrencyId": correlation_id, "operation": "STAGE"}, ConsistentRead=True,
        ProjectionExpression="file_id, source_key, source_bucket, received_at",
    ).get("Item")
    if (not receipt or receipt.get("file_id") != file_id or receipt.get("source_key") != key
            or receipt.get("source_bucket") != incoming_bucket or not receipt.get("received_at")):
        raise ValueError("Missing or inconsistent original upload receipt")
    received = datetime.fromisoformat(receipt["received_at"])
    if received.tzinfo is None or received.timestamp() > now:
        raise ValueError("Invalid original upload time")
    # An old version can become AWSCURRENT again. Check the secret's metadata,
    # not just the creation date of the value we read.
    metadata = secrets.describe_secret(SecretId=configuration.secret_arn)
    stages = metadata["VersionIdsToStages"].get(configuration.secret_version_id, [])
    if "AWSCURRENT" not in stages or received <= max(
        parameter["LastModifiedDate"], metadata["LastChangedDate"], secret["CreatedDate"]
    ):
        print(json.dumps({"outcome": "suppressed", "reason": "sender-routing-changed-since-upload"}))
        return None
    return target["topic"]


def notice(event, *, account, region, bucket_prefix, resolve_topic, now):
    if (event["source"] != "uk.gov.justice.service.managed-file-transfer"
            or event["account"] != account or event["region"] != region):
        raise ValueError("Unexpected event origin")
    kind = event["detail-type"]
    data = event["detail"]["data"]
    file_id = str(UUID(data["fileId"]))
    title = "We could not complete your file transfer"

    if kind == "FileRouted.v1":
        if (data["route"] != "quarantine" or data["scanResultStatus"] != "THREATS_FOUND"
                or data["sourceDeleted"] is not True):
            raise ValueError("Not a confirmed quarantine")
        obj = data["destinationObject"]
        expected_bucket = bucket_prefix + "quarantine"
    elif kind == "FileManualInterventionRequired.v1":
        obj = data["object"]
        if data["reasonCode"] == "ACTION_FAILED":
            title = "There was a problem delivering your file"
            expected_bucket = bucket_prefix + "clean"
        elif data["reasonCode"] in ("UNSUPPORTED_SCAN_RESULT", "PROCESSING_ERROR"):
            expected_bucket = bucket_prefix + "investigation"
        else:
            raise ValueError("Unexpected manual intervention reason")
    else:
        raise ValueError("Unexpected failure event")

    key = obj["key"]
    version = obj["versionId"]
    if (obj["bucket"] != expected_bucket or not isinstance(key, str) or not key
            or not isinstance(version, str) or version in ("", "null")):
        raise ValueError("Unexpected failure object")
    timestamp = datetime.fromisoformat(event["time"])
    if timestamp.tzinfo is None or timestamp.timestamp() > now + 300:
        raise ValueError("Invalid event time")
    if now - timestamp.timestamp() > RETENTION:
        return None
    correlation_id = str(UUID(event["detail"]["metadata"]["correlationId"]))
    topic = resolve_topic(file_id, correlation_id, key)
    if topic is None:
        return None

    operation = event["detail"]["metadata"]["idempotencyKey"]
    if not isinstance(operation, str) or not operation:
        raise ValueError("Missing failure operation identity")
    identity = hashlib.sha256(operation.encode()).hexdigest()
    return topic, {
        "version": "1.0", "source": "custom", "id": identity,
        "content": {
            "textType": "client-markdown", "title": title,
            "description": (f"MFT support reference: `{file_id}`\n"
                            f"<{SUPPORT_CHANNEL}|Contact Integration Hub> and quote this reference so we can help."),
        },
        "metadata": {"enableCustomActions": False},
    }


def publish_once(table, sns, topic, message, now, owner):
    key = {"id": "sender-failure:" + message["id"]}
    try:
        table.put_item(
            Item={**key, "owner": owner, "expiration": now + RETENTION},
            ConditionExpression="attribute_not_exists(id) OR retryable = :true",
            ExpressionAttributeValues={":true": True},
        )
    except ClientError as error:
        if error.response["Error"]["Code"] != "ConditionalCheckFailedException":
            raise
        if table.get_item(Key=key, ConsistentRead=True).get("Item", {}).get("sent"):
            return "duplicate"
        raise RuntimeError("Failure notification publication is pending or unconfirmed") from None

    # Keep the claim if SNS or the completion write times out: a retry cannot
    # establish whether the first request reached SNS.
    try:
        sns.publish(TopicArn=topic, Message=json.dumps(message))
    except ClientError as error:
        if error.response["Error"]["Code"] in SNS_THROTTLES:
            table.update_item(
                Key=key, UpdateExpression="SET retryable = :true",
                ConditionExpression="#owner = :owner AND attribute_not_exists(sent)",
                ExpressionAttributeNames={"#owner": "owner"},
                ExpressionAttributeValues={":true": True, ":owner": owner},
            )
        raise
    table.update_item(
        Key=key, UpdateExpression="SET sent = :sent",
        ConditionExpression="#owner = :owner", ExpressionAttributeNames={"#owner": "owner"},
        ExpressionAttributeValues={":sent": True, ":owner": owner},
    )
    return "published"


def lambda_handler(event, context):
    now = int(time.time())
    dynamodb = boto3.resource("dynamodb")
    bucket_prefix = os.environ["BUCKET_PREFIX"]

    def resolve_topic(file_id, correlation_id, key):
        return sender_topic(file_id, correlation_id, key, parameters=json.loads(os.environ["SENDER_PARAMETERS"]),
                            ssm=boto3.client("ssm"), workflow=dynamodb.Table(os.environ["WORKFLOW_TABLE"]),
                            secrets=boto3.client("secretsmanager"), secret_prefix=os.environ["DISPATCH_SECRET_NAME_PREFIX"],
                            incoming_bucket=bucket_prefix + "incoming", now=now)

    target = notice(event, account=os.environ["EXPECTED_ACCOUNT"], region=os.environ["AWS_REGION"],
                    bucket_prefix=bucket_prefix, resolve_topic=resolve_topic, now=now)
    if target is None:
        return "not-published"
    table = dynamodb.Table(os.environ["IDEMPOTENCY_TABLE"])
    # A final throttle after an SDK retry cannot rule out acceptance of an earlier attempt.
    sns = boto3.client("sns", config=Config(retries={"total_max_attempts": 1}))
    return publish_once(table, sns, *target, now, context.aws_request_id)
