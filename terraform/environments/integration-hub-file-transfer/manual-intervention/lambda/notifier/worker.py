"""Batch FileManualInterventionRequired.v1 events and send operator summaries to Slack via AWS Chatbot."""
import hashlib
import json
import time
import uuid
from collections import Counter
from urllib.parse import quote
from uuid import UUID

SOURCE = "uk.gov.justice.service.managed-file-transfer"
MANUAL_INTERVENTION_DETAIL_TYPE = "FileManualInterventionRequired.v1"
VALID_REASON_CODES = frozenset(
    {
        "ACTION_FAILED",
        "INVESTIGATION_REQUIRED",
        "UNSUPPORTED_SCAN_RESULT",
        "PROCESSING_ERROR",
    }
)
MAX_LISTED_ITEMS = 8


class InvalidNotification(ValueError):
    pass


def _validate_uuid(value, field_name):
    if not isinstance(value, str):
        raise InvalidNotification(f"{field_name} must be a UUID string")
    try:
        UUID(value)
    except ValueError as error:
        raise InvalidNotification(f"{field_name} must be a valid UUID") from error
    return value


def parse_record(record, config):
    if record.get("eventSource") != "aws:sqs" or record.get("eventSourceARN") != config["queue_arn"]:
        raise InvalidNotification("Unexpected queue")
    envelope = json.loads(record["body"])
    if envelope.get("Type") != "Notification" or envelope.get("TopicArn") != config["topic_arn"]:
        raise InvalidNotification("Unexpected topic")
    event = json.loads(envelope["Message"])
    if (
        event.get("source") != SOURCE
        or event.get("account") != config["account"]
        or event.get("region") != config.get("region", "eu-west-2")
        or event.get("detail-type") != MANUAL_INTERVENTION_DETAIL_TYPE
    ):
        raise InvalidNotification("Unexpected event")

    detail = event.get("detail")
    if not isinstance(detail, dict):
        raise InvalidNotification("detail must be an object")
    metadata = detail.get("metadata")
    data = detail.get("data")
    if not isinstance(metadata, dict) or not isinstance(data, dict):
        raise InvalidNotification("detail.metadata and detail.data must be objects")

    idempotency_key = metadata.get("idempotencyKey")
    if not isinstance(idempotency_key, str) or not idempotency_key:
        raise InvalidNotification("idempotencyKey must be a non-empty string")
    file_id = _validate_uuid(data.get("fileId"), "fileId")
    reason_code = data.get("reasonCode")
    if reason_code not in VALID_REASON_CODES:
        raise InvalidNotification("Unexpected reasonCode")

    action_execution_id = data.get("actionExecutionId")
    if action_execution_id is not None:
        _validate_uuid(action_execution_id, "actionExecutionId")

    obj = data.get("object")
    if not isinstance(obj, dict) or not isinstance(obj.get("key"), str) or not obj["key"]:
        raise InvalidNotification("object.key must be a non-empty string")
    bucket = obj.get("bucket")
    if not isinstance(bucket, str) or len(bucket) < 3:
        raise InvalidNotification("object.bucket must be a string")

    required_at = data.get("requiredAt")
    if not isinstance(required_at, str) or not required_at:
        raise InvalidNotification("requiredAt must be a non-empty string")

    return {
        "messageId": record["messageId"],
        "idempotencyKey": idempotency_key,
        "fileId": file_id,
        "reasonCode": reason_code,
        "actionExecutionId": action_execution_id,
        "bucket": bucket,
        "key": obj["key"],
        "requiredAt": required_at,
    }


def idempotency_record_key(idempotency_key):
    digest = hashlib.sha256(idempotency_key.encode("utf-8")).hexdigest()
    return f"notify#{digest}"


def _retention_hint(bucket, environment):
    if "investigation" in bucket:
        return "investigation — 7d retention" if environment == "production" else "investigation — 1d retention"
    if "clean" in bucket:
        return "clean — 1d retention"
    return "check bucket retention"


def format_summary_message(items, environment):
    count = len(items)
    counts = Counter(item["reasonCode"] for item in items)
    counts_line = " | ".join(f"{code}: {counts[code]}" for code in sorted(counts))
    timestamps = sorted(item["requiredAt"] for item in items)
    window_line = (
        f"Time: {timestamps[0]}"
        if timestamps[0] == timestamps[-1]
        else f"Window: {timestamps[0]} to {timestamps[-1]}"
    )

    lines = [counts_line, window_line, "", "Affected files (URL-encoded):"]
    for item in items[:MAX_LISTED_ITEMS]:
        # URL-encode keys so user-controlled names cannot inject Slack mentions or links.
        encoded_key = quote(item["key"], safe="/")
        parts = [f"fileId: {item['fileId']}"]
        if item["actionExecutionId"]:
            parts.append(f"execution: {item['actionExecutionId']}")
        parts.append(_retention_hint(item["bucket"], environment))
        lines.append(f"• [{item['reasonCode']}] {encoded_key} ({', '.join(parts)})")

    remaining = count - MAX_LISTED_ITEMS
    if remaining > 0:
        lines.append(f"• ...and {remaining} more")

    noun = "file" if count == 1 else "files"
    batch_id = str(
        uuid.uuid5(
            uuid.NAMESPACE_URL,
            ":".join(sorted(item["idempotencyKey"] for item in items)),
        )
    )
    return {
        "version": "1.0",
        "source": "custom",
        "id": batch_id,
        "content": {
            "textType": "client-markdown",
            "title": f"Manual intervention required ({count} {noun})",
            "description": "\n".join(lines),
            "nextSteps": [
                "Search CloudWatch logs by fileId or actionExecutionId before bucket lifecycle expiry.",
                "Follow the File Transfer Service operations guide for investigation and recovery.",
            ],
        },
        "metadata": {"enableCustomActions": False},
    }


def process_batch(records, config, store, send, clock=time.time):
    now = int(clock())
    failures = []
    claimed = []
    duplicates = 0

    for record in records:
        message_id = record["messageId"]
        try:
            item = parse_record(record, config)
            store_key = idempotency_record_key(item["idempotencyKey"])
            if not store.claim(store_key, now):
                duplicates += 1
                continue
            item["storeKey"] = store_key
            claimed.append(item)
        except Exception:
            failures.append({"itemIdentifier": message_id})

    published = 0
    if claimed:
        payload = format_summary_message(claimed, config.get("environment", "development"))
        try:
            send(config["slack_topic_arn"], payload)
        except Exception:
            # Leave leases on failure so SQS retries can safely re-attempt notification.
            for item in claimed:
                failures.append({"itemIdentifier": item["messageId"]})
            return {
                "batchItemFailures": failures,
                "published": 0,
                "duplicates": duplicates,
                "failed": len(failures),
            }

        for item in claimed:
            store.complete(item["storeKey"])
        published = len(claimed)

    return {
        "batchItemFailures": failures,
        "published": published,
        "duplicates": duplicates,
        "failed": len(failures),
    }


class Store:
    def __init__(self, table):
        self.table = table

    def claim(self, key, now):
        try:
            self.table.put_item(
                Item={
                    "id": key,
                    "status": "IN_PROGRESS",
                    "leaseUntil": now + 960,
                    "expiresAt": now + 14 * 86400,
                },
                ConditionExpression="attribute_not_exists(id) OR (#s = :working AND leaseUntil < :now)",
                ExpressionAttributeNames={"#s": "status"},
                ExpressionAttributeValues={":working": "IN_PROGRESS", ":now": now},
            )
            return True
        except Exception as error:
            if getattr(error, "response", {}).get("Error", {}).get("Code") != "ConditionalCheckFailedException":
                raise
            item = self.table.get_item(Key={"id": key}, ConsistentRead=True).get("Item", {})
            if item.get("status") == "SENT":
                return False
            raise RuntimeError("Notification already in progress") from None

    def complete(self, key):
        self.table.update_item(
            Key={"id": key},
            UpdateExpression="SET #s = :sent",
            ExpressionAttributeNames={"#s": "status"},
            ExpressionAttributeValues={":sent": "SENT"},
        )
