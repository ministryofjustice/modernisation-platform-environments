import hashlib
import json
import os
from datetime import datetime

import boto3
from aws_lambda_powertools import Logger
from aws_lambda_powertools.utilities.idempotency import (
    DynamoDBPersistenceLayer,
    IdempotencyConfig,
    idempotent,
)
from aws_lambda_powertools.utilities.idempotency.exceptions import (
    IdempotencyItemNotFoundError,
)


eventbridge = boto3.client("events")
dynamodb = boto3.client("dynamodb")
s3 = boto3.client("s3")
logger = Logger(service="integration-hub-file-transfer-file-received-adapter")
KEY_PREFIX = "managed-file-transfer/file-received-adapter"
persistence_layer = DynamoDBPersistenceLayer(
    table_name=os.environ["IDEMPOTENCY_TABLE"]
)
idempotency_config = IdempotencyConfig(
    event_key_jmespath='[detail.bucket.name, detail.object.key, detail.object."version-id"]',
    payload_validation_jmespath='[source, "detail-type", detail.bucket.name, detail.object.key, detail.object."version-id", detail.object.size]',
    raise_on_no_idempotency_key=True,
    expires_after_seconds=int(os.environ["IDEMPOTENCY_EXPIRY_SECONDS"]),
)
legacy_idempotency_config = IdempotencyConfig(
    event_key_jmespath="id",
    payload_validation_jmespath='[source, "detail-type", detail]',
    raise_on_no_idempotency_key=False,
    expires_after_seconds=int(os.environ["IDEMPOTENCY_EXPIRY_SECONDS"]),
)
legacy_persistence_layer = DynamoDBPersistenceLayer(
    table_name=os.environ["IDEMPOTENCY_TABLE"]
)
legacy_persistence_layer.configure(
    config=legacy_idempotency_config,
    key_prefix=KEY_PREFIX,
)


def _required(value, field_name):
    if value is None or value == "":
        raise ValueError(f"Missing required field: {field_name}")
    return value


def _file_id(bucket_name, object_key, version_id):
    import uuid

    object_version = f"{bucket_name}:{object_key}:{version_id}"
    digest = hashlib.sha256(object_version.encode("utf-8")).digest()
    return str(uuid.UUID(bytes=digest[:16], version=5))


def _provenance(bucket_name, object_key, version_id):
    response = s3.head_object(
        Bucket=bucket_name,
        Key=object_key,
        VersionId=version_id,
    )
    metadata = response.get("Metadata") or {}
    transfer_ticket = metadata.get("transfer-ticket")
    if transfer_ticket:
        provenance = {
            "ingressMethod": "api",
            "transferTicket": transfer_ticket,
        }
        client_id = metadata.get("client-id")
        if client_id:
            provenance["clientId"] = client_id
        return provenance
    return {"ingressMethod": "s3"}


def _parse_source_event(event):
    if event.get("source") != "aws.s3":
        raise ValueError("Event source must be aws.s3")
    if event.get("detail-type") != "Object Created":
        raise ValueError("Event detail-type must be Object Created")

    detail = _required(event.get("detail"), "detail")
    bucket = _required(detail.get("bucket"), "detail.bucket")
    bucket_name = _required(bucket.get("name"), "detail.bucket.name")
    if bucket_name != os.environ["INCOMING_BUCKET_NAME"]:
        raise ValueError("Event bucket does not match the configured incoming bucket")

    object_detail = _required(detail.get("object"), "detail.object")
    object_key = _required(object_detail.get("key"), "detail.object.key")
    version_id = _required(
        object_detail.get("version-id"), "detail.object.version-id"
    )
    size_bytes = _required(object_detail.get("size"), "detail.object.size")
    file_id = _file_id(bucket_name, object_key, version_id)

    return {
        "bucket_name": bucket_name,
        "object_key": object_key,
        "version_id": version_id,
        "size_bytes": size_bytes,
        "file_id": file_id,
    }


def _is_stage_completed(file_id):
    workflow_table = os.environ.get("WORKFLOW_IDEMPOTENCY_TABLE")
    if not workflow_table:
        return False

    response = dynamodb.get_item(
        TableName=workflow_table,
        Key={
            "concurrencyId": {"S": file_id},
            "operation": {"S": "STAGE"},
        },
        ConsistentRead=True,
    )
    item = response.get("Item")
    return bool(item and item.get("status", {}).get("S") == "COMPLETED")


def _build_detail(event, parsed=None):
    parsed = parsed or _parse_source_event(event)
    bucket_name = parsed["bucket_name"]
    object_key = parsed["object_key"]
    version_id = parsed["version_id"]
    size_bytes = parsed["size_bytes"]
    file_id = parsed["file_id"]

    return {
        "metadata": {
            "correlationId": file_id,
            "idempotencyKey": f"{bucket_name}:{object_key}:{version_id}",
        },
        "data": {
            "fileId": file_id,
            "object": {
                "bucket": bucket_name,
                "key": object_key,
                "versionId": version_id,
                "sizeBytes": size_bytes,
            },
            "provenance": _provenance(bucket_name, object_key, version_id),
        },
    }


def _event_time(event):
    value = _required(event.get("time"), "time")

    try:
        return datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError as error:
        raise ValueError("Event time must be an ISO 8601 timestamp") from error


def _legacy_completed_result(event):
    try:
        record = legacy_persistence_layer.get_record(data=event)
    except IdempotencyItemNotFoundError:
        return None

    if record is None or record.is_expired or record.status != "COMPLETED":
        return None

    return record.response_json_as_dict()


@logger.inject_lambda_context(clear_state=True, log_event=False)
@idempotent(
    persistence_store=persistence_layer,
    config=idempotency_config,
    key_prefix=KEY_PREFIX,
)
def lambda_handler(event, _context):
    source_event_id = event.get("id")

    try:
        legacy_result = _legacy_completed_result(event)
        if legacy_result is not None:
            logger.info(
                "Reused completed legacy idempotency record",
                extra={"source_event_id": source_event_id},
            )
            return legacy_result

        parsed = _parse_source_event(event)
        if _is_stage_completed(parsed["file_id"]):
            logger.info(
                "Skipped already-staged object version",
                extra={
                    "file_id": parsed["file_id"],
                    "source_event_id": source_event_id,
                },
            )
            return {"eventId": None, "alreadyStaged": True}

        response = eventbridge.put_events(
            Entries=[
                {
                    "Source": "uk.gov.justice.service.managed-file-transfer",
                    "DetailType": "FileReceived.v1",
                    "Detail": json.dumps(
                        _build_detail(event, parsed=parsed), separators=(",", ":")
                    ),
                    "EventBusName": os.environ["EVENT_BUS_ARN"],
                    "Resources": [
                        f"arn:aws:s3:::{parsed['bucket_name']}/{parsed['object_key']}"
                    ],
                    "Time": _event_time(event),
                }
            ]
        )

        if response.get("FailedEntryCount", 0) > 0:
            raise RuntimeError(
                f"Failed to publish FileReceived.v1 event: {response['Entries']}"
            )

        destination_event_id = response["Entries"][0]["EventId"]
        logger.info(
            "Published FileReceived.v1 event",
            extra={
                "destination_event_id": destination_event_id,
                "source_event_id": source_event_id,
            },
        )
        return {"eventId": destination_event_id}
    except Exception:
        logger.exception(
            "Failed to transform or publish S3 Object Created event",
            extra={"source_event_id": source_event_id},
        )
        raise