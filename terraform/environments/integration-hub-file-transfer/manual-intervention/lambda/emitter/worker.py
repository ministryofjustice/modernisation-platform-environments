"""Map investigation routes and failed action completions to FileManualInterventionRequired.v1."""
import hashlib
import json
import re
import time
from datetime import datetime, timezone
from uuid import UUID

SOURCE = "uk.gov.justice.service.managed-file-transfer"
MANUAL_INTERVENTION_DETAIL_TYPE = "FileManualInterventionRequired.v1"
# Keep the lease above the 60s Lambda timeout but below the 360s SQS visibility timeout
# so every SQS retry can attempt publication after a failed invocation.
LEASE_DURATION_SECONDS = 120
# Reserve enough time inside the 60s Lambda timeout to return partial batch failures
# instead of hitting a hard timeout on slow SDK calls or retries (2 total attempts
# with 2s connect / 3s read timeouts fit comfortably inside the 15s per-call reserve).
RECORD_DEADLINE_RESERVE_MS = 30_000
AWS_CALL_DEADLINE_RESERVE_MS = 15_000

INVESTIGATION_REASON_CODES = {
    "UNSUPPORTED": "UNSUPPORTED_SCAN_RESULT",
    "FAILED": "PROCESSING_ERROR",
    "ACCESS_DENIED": "PROCESSING_ERROR",
}


class InvalidEvent(ValueError):
    pass


class DeadlineExceeded(RuntimeError):
    pass


class EmissionInProgress(RuntimeError):
    pass


def _ensure_time_remaining(remaining_time_ms, reserve_ms, operation):
    if remaining_time_ms is not None and remaining_time_ms() <= reserve_ms:
        raise DeadlineExceeded(f"Insufficient remaining time before {operation}")


def _validate_uuid(value, field_name):
    if not isinstance(value, str):
        raise InvalidEvent(f"{field_name} must be a UUID string")
    try:
        parsed = UUID(value)
    except ValueError as error:
        raise InvalidEvent(f"{field_name} must be a valid UUID") from error
    if str(parsed) != value.lower():
        raise InvalidEvent(f"{field_name} must be a canonical hyphenated UUID")
    return str(parsed)


def _validate_s3_object(obj, field_name):
    if not isinstance(obj, dict):
        raise InvalidEvent(f"{field_name} must be an object")
    bucket = obj.get("bucket")
    key = obj.get("key")
    version_id = obj.get("versionId")
    size_bytes = obj.get("sizeBytes")
    if not isinstance(bucket, str) or len(bucket) < 3:
        raise InvalidEvent(f"{field_name}.bucket must be a string of at least 3 chars")
    if not isinstance(key, str) or not key:
        raise InvalidEvent(f"{field_name}.key must be a non-empty string")
    if not isinstance(version_id, str) or version_id in ("", "null"):
        raise InvalidEvent(f"{field_name}.versionId must be a non-empty string")
    if not isinstance(size_bytes, int) or isinstance(size_bytes, bool) or size_bytes < 0:
        raise InvalidEvent(f"{field_name}.sizeBytes must be a non-negative integer")
    return {
        "bucket": bucket,
        "key": key,
        "versionId": version_id,
        "sizeBytes": size_bytes,
    }


def _sanitise_code(value):
    if not isinstance(value, str) or not value.strip():
        return "UNKNOWN_ERROR"
    cleaned = re.sub(r"[^A-Za-z0-9_.-]+", "_", value.strip())[:64]
    return cleaned or "UNKNOWN_ERROR"


def parse_record(record, config):
    if record.get("eventSource") != "aws:sqs" or record.get("eventSourceARN") != config["queue_arn"]:
        raise InvalidEvent("Unexpected queue")
    event = json.loads(record["body"])
    if (
        not isinstance(event, dict)
        or event.get("source") != SOURCE
        or event.get("account") != config["account"]
        or event.get("region") != config.get("region", "eu-west-2")
    ):
        raise InvalidEvent("Unexpected event envelope")
    _validate_uuid(event.get("id"), "id")
    detail = event.get("detail")
    if not isinstance(detail, dict):
        raise InvalidEvent("detail must be an object")
    metadata = detail.get("metadata")
    data = detail.get("data")
    if not isinstance(metadata, dict) or not isinstance(data, dict):
        raise InvalidEvent("detail.metadata and detail.data must be objects")
    _validate_uuid(metadata.get("correlationId"), "detail.metadata.correlationId")
    return event


def build_manual_intervention_detail(event, required_at=None):
    detail_type = event.get("detail-type")
    metadata = event["detail"]["metadata"]
    data = event["detail"]["data"]
    timestamp = (required_at or datetime.now(timezone.utc)).isoformat().replace("+00:00", "Z")
    file_id = _validate_uuid(data.get("fileId"), "detail.data.fileId")

    if detail_type == "FileRouted.v1":
        route = data.get("route")
        if route in ("clean", "quarantine"):
            return None
        if route != "investigation":
            raise InvalidEvent("Unexpected route")
        scan_status = data.get("scanResultStatus")
        reason_code = INVESTIGATION_REASON_CODES.get(scan_status)
        if not reason_code:
            raise InvalidEvent("Unexpected scanResultStatus for investigation route")
        obj = _validate_s3_object(data.get("destinationObject"), "detail.data.destinationObject")
        idempotency_key = f"manual-intervention:{file_id}"
        out_data = {
            "fileId": file_id,
            "object": obj,
            "reasonCode": reason_code,
            "description": f"The object was routed to investigation after GuardDuty reported {scan_status}.",
            "requiredAt": timestamp,
        }
    elif detail_type == "FileActionExecutionCompleted.v1":
        status = data.get("status")
        if status == "succeeded":
            return None
        if status != "failed":
            raise InvalidEvent("Unexpected completion status")
        action_execution_id = _validate_uuid(data.get("actionExecutionId"), "detail.data.actionExecutionId")
        obj = _validate_s3_object(data.get("object"), "detail.data.object")
        failure = data.get("failure")
        if not isinstance(failure, dict):
            raise InvalidEvent("detail.data.failure must be an object")
        failure_code = _sanitise_code(failure.get("code"))
        idempotency_key = f"manual-intervention:{action_execution_id}"
        out_data = {
            "fileId": file_id,
            "object": obj,
            "actionExecutionId": action_execution_id,
            "reasonCode": "ACTION_FAILED",
            "description": f"Delivery action failed with code {failure_code} after exhausting retries.",
            "requiredAt": timestamp,
        }
    else:
        raise InvalidEvent("Unexpected detail-type")

    return {
        "metadata": {
            "correlationId": metadata["correlationId"],
            "causationId": event["id"],
            "idempotencyKey": idempotency_key,
        },
        "data": out_data,
    }


def idempotency_record_key(idempotency_key):
    digest = hashlib.sha256(idempotency_key.encode("utf-8")).hexdigest()
    return f"emit#{digest}"


def process(record, config, store, publish, clock=time.time, remaining_time_ms=None, log=None):
    now = int(clock())
    event = parse_record(record, config)
    detail = build_manual_intervention_detail(
        event,
        required_at=datetime.fromtimestamp(now, tz=timezone.utc),
    )
    if detail is None:
        result = {"outcome": "ignored"}
        if log is not None:
            log(result)
        return result

    key = idempotency_record_key(detail["metadata"]["idempotencyKey"])
    _ensure_time_remaining(remaining_time_ms, AWS_CALL_DEADLINE_RESERVE_MS, "dynamodb.claim")
    if not store.claim(key, now, remaining_time_ms=remaining_time_ms):
        result = {"outcome": "duplicate", "reasonCode": detail["data"]["reasonCode"]}
        if log is not None:
            log(result)
        return result

    # Leave the lease on failure so SQS retries can safely re-attempt publication.
    _ensure_time_remaining(remaining_time_ms, AWS_CALL_DEADLINE_RESERVE_MS, "events.put_events")
    publish(config["event_bus_name"], detail)
    result = {"outcome": "emitted", "reasonCode": detail["data"]["reasonCode"]}
    # Log successful publication before the completion write so a timed-out
    # DynamoDB response that still committed EMITTED cannot hide the alarm signal.
    if log is not None:
        log(result)
    _ensure_time_remaining(remaining_time_ms, AWS_CALL_DEADLINE_RESERVE_MS, "dynamodb.complete")
    store.complete(key)
    return result


def process_batch(records, config, store, publish, *, clock=time.time, remaining_time_ms=None, log=None):
    failures = []
    emit_log = log or (lambda _entry: None)

    for index, record in enumerate(records):
        if remaining_time_ms is not None and remaining_time_ms() <= RECORD_DEADLINE_RESERVE_MS:
            emit_log({"outcome": "deferred", "remainingRecords": len(records) - index})
            for remaining in records[index:]:
                failures.append({"itemIdentifier": remaining["messageId"]})
            break
        try:
            process(
                record,
                config,
                store,
                publish,
                clock=clock,
                remaining_time_ms=remaining_time_ms,
                log=emit_log,
            )
        except DeadlineExceeded:
            emit_log({"outcome": "deferred", "remainingRecords": len(records) - index})
            for remaining in records[index:]:
                failures.append({"itemIdentifier": remaining["messageId"]})
            break
        except EmissionInProgress:
            emit_log({"outcome": "deferred", "reason": "in_progress"})
            failures.append({"itemIdentifier": record["messageId"]})
        except Exception:
            # Avoid logging file metadata, object keys, or SDK exception details.
            emit_log({"outcome": "failed"})
            failures.append({"itemIdentifier": record["messageId"]})

    return {"batchItemFailures": failures}


class Store:
    def __init__(self, table):
        self.table = table

    def claim(self, key, now, remaining_time_ms=None):
        try:
            self.table.put_item(
                Item={
                    "id": key,
                    "status": "IN_PROGRESS",
                    "leaseUntil": now + LEASE_DURATION_SECONDS,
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
            _ensure_time_remaining(remaining_time_ms, AWS_CALL_DEADLINE_RESERVE_MS, "dynamodb.get_item")
            item = self.table.get_item(Key={"id": key}, ConsistentRead=True).get("Item", {})
            if item.get("status") == "EMITTED":
                return False
            raise EmissionInProgress("Emission already in progress") from None

    def complete(self, key):
        self.table.update_item(
            Key={"id": key},
            UpdateExpression="SET #s = :emitted",
            ExpressionAttributeNames={"#s": "status"},
            ExpressionAttributeValues={":emitted": "EMITTED"},
        )
