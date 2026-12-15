import json
import unittest
from pathlib import Path

from worker import (
    MANUAL_INTERVENTION_DETAIL_TYPE,
    SOURCE,
    InvalidEvent,
    Store,
    build_manual_intervention_detail,
    process,
)

SCHEMA_PATH = Path(__file__).resolve().parents[4] / "schemas" / "FileManualInterventionRequired.v1.json"

CONFIG = {
    "queue_arn": "arn:aws:sqs:eu-west-2:123456789012:integration-hub-file-transfer-manual-intervention-ingest",
    "topic_arn": "arn:aws:sns:eu-west-2:123456789012:integration-hub-file-transfer-manual-intervention-ingest",
    "account": "123456789012",
    "region": "eu-west-2",
    "event_bus_name": "integration-hub-file-transfer",
}


class FakeTable:
    def __init__(self):
        self.items = {}

    def put_item(self, Item, ConditionExpression, ExpressionAttributeNames, ExpressionAttributeValues):
        existing = self.items.get(Item["id"])
        if existing is not None:
            can_take_over = (
                existing["status"] == ExpressionAttributeValues[":working"]
                and existing["leaseUntil"] < ExpressionAttributeValues[":now"]
            )
            if not can_take_over:
                error = RuntimeError("ConditionalCheckFailed")
                error.response = {"Error": {"Code": "ConditionalCheckFailedException"}}
                raise error
        self.items[Item["id"]] = dict(Item)

    def get_item(self, Key, ConsistentRead=True):
        item = self.items.get(Key["id"])
        return {"Item": dict(item)} if item is not None else {}

    def update_item(self, Key, UpdateExpression, ExpressionAttributeNames, ExpressionAttributeValues):
        self.items[Key["id"]]["status"] = ExpressionAttributeValues[":emitted"]


def sqs_record(event, message_id="msg-1"):
    return {
        "messageId": message_id,
        "eventSource": "aws:sqs",
        "eventSourceARN": CONFIG["queue_arn"],
        "body": json.dumps(
            {
                "Type": "Notification",
                "TopicArn": CONFIG["topic_arn"],
                "Message": json.dumps(event),
            }
        ),
    }


def file_routed_event(route="investigation", scan_status="UNSUPPORTED"):
    return {
        "version": "0",
        "id": "aa88e95a-159c-40c1-9e7b-38d00b0b6169",
        "detail-type": "FileRouted.v1",
        "source": SOURCE,
        "account": "123456789012",
        "time": "2026-12-11T10:00:00Z",
        "region": "eu-west-2",
        "detail": {
            "metadata": {
                "correlationId": "7d9f4e4c-0e0f-4a5b-8b4e-4ab1f28fd1d1",
                "causationId": "c5dc9cb4-3b1f-4f01-a4c6-41b30e11d790",
                "idempotencyKey": "route:investigation:inv-bucket:example/report.csv:5Ni",
            },
            "data": {
                "fileId": "3f4e3d7a-4e2f-4bc2-9c4e-5f1ef2d4c501",
                "sourceObject": {
                    "bucket": "processing",
                    "key": "example/report.csv",
                    "versionId": "4Mh",
                    "sizeBytes": 4096,
                },
                "destinationObject": {
                    "bucket": "investigation",
                    "key": "example/report.csv",
                    "versionId": "5Ni",
                    "sizeBytes": 4096,
                },
                "route": route,
                "scanResultStatus": scan_status,
                "sourceDeleted": True,
            },
        },
    }


def action_completed_event(status="failed", failure_code="DeliveryAttemptsExhausted"):
    data = {
        "fileId": "3f4e3d7a-4e2f-4bc2-9c4e-5f1ef2d4c501",
        "object": {
            "bucket": "clean",
            "key": "dms1981/report.csv",
            "versionId": "5Ni",
            "sizeBytes": 4096,
        },
        "actionDefinitionId": "arn:aws:secretsmanager:eu-west-2:123456789012:secret:example",
        "actionExecutionId": "b1d4e7c2-f073-4ed4-9565-a4c31c54bd7f",
        "status": status,
        "completedAt": "2026-12-11T10:05:00Z",
    }
    if status == "failed":
        data["failure"] = {
            "code": failure_code,
            "message": "Sensitive internal details should not be copied",
            "retryable": False,
        }
    return {
        "version": "0",
        "id": "6cf0aa2e-1df5-42a8-99f7-4b8b8df9c4f3",
        "detail-type": "FileActionExecutionCompleted.v1",
        "source": SOURCE,
        "account": "123456789012",
        "time": "2026-12-11T10:05:00Z",
        "region": "eu-west-2",
        "detail": {
            "metadata": {
                "correlationId": "7d9f4e4c-0e0f-4a5b-8b4e-4ab1f28fd1d1",
                "causationId": "2bd32cbb-c3e2-4b62-8b53-90ea0a7a4de5",
                "idempotencyKey": "action-complete:b1d4e7c2-f073-4ed4-9565-a4c31c54bd7f",
            },
            "data": data,
        },
    }


def validate_against_schema(envelope, schema):
    for required_key in schema["required"]:
        assert required_key in envelope, f"Missing required top-level key: {required_key}"
    allowed_top = set(schema["properties"].keys())
    assert set(envelope.keys()).issubset(allowed_top), f"Unexpected top-level keys: {set(envelope.keys()) - allowed_top}"

    detail_schema = schema["properties"]["detail"]
    detail = envelope["detail"]
    assert set(detail.keys()) == set(detail_schema["required"])

    meta_schema = schema["definitions"]["eventMetadata"]
    meta = detail["metadata"]
    assert set(meta.keys()) == set(meta_schema["required"])

    data_schema = detail_schema["properties"]["data"]
    data = detail["data"]
    for required_key in data_schema["required"]:
        assert required_key in data, f"Missing required detail.data key: {required_key}"
    assert set(data.keys()).issubset(set(data_schema["properties"].keys()))
    assert data["reasonCode"] in data_schema["properties"]["reasonCode"]["enum"]

    obj_schema = schema["definitions"]["s3Object"]
    assert set(data["object"].keys()) == set(obj_schema["required"])


class EmitterWorkerTests(unittest.TestCase):
    def setUp(self):
        self.table = FakeTable()
        self.store = Store(self.table)
        self.published = []
        self.schema = json.loads(SCHEMA_PATH.read_text(encoding="utf-8"))

    def _publish(self, bus_name, detail):
        self.published.append((bus_name, detail))

    def test_investigation_unsupported_emits_schema_valid_event(self):
        record = sqs_record(file_routed_event(route="investigation", scan_status="UNSUPPORTED"))
        result = process(record, CONFIG, self.store, self._publish, clock=lambda: 1_765_447_200)

        self.assertEqual(result, {"outcome": "emitted", "reasonCode": "UNSUPPORTED_SCAN_RESULT"})
        self.assertEqual(len(self.published), 1)
        bus, detail = self.published[0]
        self.assertEqual(bus, "integration-hub-file-transfer")
        self.assertEqual(detail["metadata"]["causationId"], "aa88e95a-159c-40c1-9e7b-38d00b0b6169")
        self.assertEqual(
            detail["metadata"]["idempotencyKey"],
            "manual-intervention:3f4e3d7a-4e2f-4bc2-9c4e-5f1ef2d4c501",
        )
        self.assertNotIn("actionExecutionId", detail["data"])

        envelope = {
            "version": "0",
            "id": "b6a791a8-cada-4fa0-9f49-26e25d4531ce",
            "detail-type": MANUAL_INTERVENTION_DETAIL_TYPE,
            "source": SOURCE,
            "account": "123456789012",
            "time": "2026-12-11T10:00:00Z",
            "region": "eu-west-2",
            "detail": detail,
        }
        validate_against_schema(envelope, self.schema)

    def test_investigation_failed_maps_to_processing_error(self):
        record = sqs_record(file_routed_event(route="investigation", scan_status="FAILED"))
        result = process(record, CONFIG, self.store, self._publish, clock=lambda: 1_765_447_200)

        self.assertEqual(result, {"outcome": "emitted", "reasonCode": "PROCESSING_ERROR"})
        self.assertEqual(self.published[0][1]["data"]["reasonCode"], "PROCESSING_ERROR")

    def test_action_failed_emits_schema_valid_event_without_leaking_raw_message(self):
        record = sqs_record(action_completed_event(status="failed", failure_code="SftpAuthFailed"))
        result = process(record, CONFIG, self.store, self._publish, clock=lambda: 1_765_447_500)

        self.assertEqual(result, {"outcome": "emitted", "reasonCode": "ACTION_FAILED"})
        detail = self.published[0][1]
        self.assertEqual(detail["data"]["actionExecutionId"], "b1d4e7c2-f073-4ed4-9565-a4c31c54bd7f")
        self.assertIn("SftpAuthFailed", detail["data"]["description"])
        self.assertNotIn("Sensitive internal details", detail["data"]["description"])

        envelope = {
            "version": "0",
            "id": "b6a791a8-cada-4fa0-9f49-26e25d4531ce",
            "detail-type": MANUAL_INTERVENTION_DETAIL_TYPE,
            "source": SOURCE,
            "account": "123456789012",
            "time": "2026-12-11T10:05:00Z",
            "region": "eu-west-2",
            "detail": detail,
        }
        validate_against_schema(envelope, self.schema)

    def test_clean_quarantine_and_succeeded_events_are_ignored(self):
        for event in (
            file_routed_event(route="clean", scan_status="NO_THREATS_FOUND"),
            file_routed_event(route="quarantine", scan_status="THREATS_FOUND"),
            action_completed_event(status="succeeded"),
        ):
            result = process(sqs_record(event), CONFIG, self.store, self._publish, clock=lambda: 1_765_447_200)
            self.assertEqual(result, {"outcome": "ignored"})
        self.assertEqual(self.published, [])

    def test_duplicate_event_is_deduplicated(self):
        record = sqs_record(action_completed_event(status="failed"))
        first = process(record, CONFIG, self.store, self._publish, clock=lambda: 1_765_447_500)
        second = process(record, CONFIG, self.store, self._publish, clock=lambda: 1_765_447_510)

        self.assertEqual(first["outcome"], "emitted")
        self.assertEqual(second["outcome"], "duplicate")
        self.assertEqual(len(self.published), 1)

    def test_failed_publish_allows_retry_after_lease_expiry(self):
        record = sqs_record(action_completed_event(status="failed"))

        def failing_publish(_bus, _detail):
            raise RuntimeError("EventBridge unavailable")

        with self.assertRaises(RuntimeError):
            process(record, CONFIG, self.store, failing_publish, clock=lambda: 1_000)

        # Active lease blocks concurrent retry during the 120s window
        with self.assertRaises(RuntimeError):
            process(record, CONFIG, self.store, self._publish, clock=lambda: 1_060)

        # Lease has expired well before the 360s SQS visibility retry
        retried = process(record, CONFIG, self.store, self._publish, clock=lambda: 1_360)
        self.assertEqual(retried["outcome"], "emitted")
        self.assertEqual(len(self.published), 1)

    def test_unexpected_queue_raises_invalid_event(self):
        record = sqs_record(action_completed_event(status="failed"))
        record["eventSourceARN"] = "arn:aws:sqs:eu-west-2:123456789012:wrong-queue"
        with self.assertRaises(InvalidEvent):
            process(record, CONFIG, self.store, self._publish)

    def test_noncanonical_uuids_raise_invalid_event(self):
        for bad_uuid in (
            "urn:uuid:3f4e3d7a-4e2f-4bc2-9c4e-5f1ef2d4c501",
            "{3f4e3d7a-4e2f-4bc2-9c4e-5f1ef2d4c501}",
            "3f4e3d7a4e2f4bc29c4e5f1ef2d4c501",
        ):
            event = file_routed_event(route="investigation", scan_status="UNSUPPORTED")
            event["detail"]["data"]["fileId"] = bad_uuid
            with self.assertRaises(InvalidEvent):
                process(sqs_record(event), CONFIG, self.store, self._publish)
        self.assertEqual(self.published, [])


if __name__ == "__main__":
    unittest.main()
