import json
import unittest
import uuid

from worker import MANUAL_INTERVENTION_DETAIL_TYPE, MAX_LISTED_ITEMS, SOURCE, Store, process_batch

CONFIG = {
    "queue_arn": "arn:aws:sqs:eu-west-2:123456789012:integration-hub-file-transfer-manual-intervention-notify",
    "topic_arn": "arn:aws:sns:eu-west-2:123456789012:integration-hub-file-transfer-manual-intervention-notify",
    "slack_topic_arn": "arn:aws:sns:eu-west-2:123456789012:integration-hub-file-transfer-manual-intervention-slack",
    "account": "123456789012",
    "region": "eu-west-2",
    "environment": "production",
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
        self.items[Key["id"]]["status"] = ExpressionAttributeValues[":sent"]


def intervention_record(
    message_id,
    *,
    reason_code="ACTION_FAILED",
    key="dms1981/report.csv",
    bucket="integration-hub-file-transfer-production-clean",
    file_id=None,
    action_execution_id=None,
    required_at="2026-12-11T10:05:00Z",
    idempotency_key=None,
):
    file_id = file_id or str(uuid.uuid4())
    data = {
        "fileId": file_id,
        "object": {
            "bucket": bucket,
            "key": key,
            "versionId": "v1",
            "sizeBytes": 1024,
        },
        "reasonCode": reason_code,
        "description": "Manual intervention required.",
        "requiredAt": required_at,
    }
    if action_execution_id:
        data["actionExecutionId"] = action_execution_id
    event = {
        "version": "0",
        "id": str(uuid.uuid4()),
        "detail-type": MANUAL_INTERVENTION_DETAIL_TYPE,
        "source": SOURCE,
        "account": "123456789012",
        "time": required_at,
        "region": "eu-west-2",
        "detail": {
            "metadata": {
                "correlationId": str(uuid.uuid4()),
                "causationId": str(uuid.uuid4()),
                "idempotencyKey": idempotency_key or f"manual-intervention:{file_id}",
            },
            "data": data,
        },
    }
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


class NotifierWorkerTests(unittest.TestCase):
    def setUp(self):
        self.table = FakeTable()
        self.store = Store(self.table)
        self.sent = []

    def _send(self, topic_arn, payload):
        self.sent.append((topic_arn, payload))

    def test_batch_coalesces_into_single_slack_summary_and_sanitises_keys(self):
        records = [
            intervention_record(
                "msg-1",
                reason_code="ACTION_FAILED",
                key="dms1981/<!channel> bad report.csv",
                action_execution_id="b1d4e7c2-f073-4ed4-9565-a4c31c54bd7f",
                required_at="2026-12-11T10:00:00Z",
            ),
            intervention_record(
                "msg-2",
                reason_code="UNSUPPORTED_SCAN_RESULT",
                key="example/archive.7z",
                bucket="integration-hub-file-transfer-production-investigation",
                required_at="2026-12-11T10:04:00Z",
            ),
        ]

        result = process_batch(records, CONFIG, self.store, self._send, clock=lambda: 1_765_447_500)

        self.assertEqual(result["batchItemFailures"], [])
        self.assertEqual(result["published"], 2)
        self.assertEqual(len(self.sent), 1)

        topic_arn, payload = self.sent[0]
        self.assertEqual(topic_arn, CONFIG["slack_topic_arn"])
        self.assertEqual(payload["version"], "1.0")
        self.assertEqual(payload["source"], "custom")
        self.assertFalse(payload["metadata"]["enableCustomActions"])
        self.assertEqual(payload["content"]["title"], "Manual intervention required (2 files)")
        description = payload["content"]["description"]
        self.assertIn("ACTION_FAILED: 1 | UNSUPPORTED_SCAN_RESULT: 1", description)
        self.assertIn("dms1981/%3C%21channel%3E%20bad%20report.csv", description)
        self.assertNotIn("<!channel>", description)
        self.assertIn("investigation — 7d retention", description)
        self.assertIn("clean — 1d retention", description)

    def test_large_batch_caps_listed_filenames(self):
        records = [intervention_record(f"msg-{i}", key=f"team/file-{i}.csv") for i in range(MAX_LISTED_ITEMS + 4)]

        result = process_batch(records, CONFIG, self.store, self._send, clock=lambda: 1_765_447_500)

        self.assertEqual(result["published"], MAX_LISTED_ITEMS + 4)
        self.assertEqual(len(self.sent), 1)
        self.assertIn("• ...and 4 more", self.sent[0][1]["content"]["description"])

    def test_duplicates_are_skipped_without_sending_empty_summary(self):
        rec = intervention_record("msg-1", idempotency_key="manual-intervention:fixed-id")
        first = process_batch([rec], CONFIG, self.store, self._send, clock=lambda: 1_000)
        second = process_batch([rec], CONFIG, self.store, self._send, clock=lambda: 1_010)

        self.assertEqual(first["published"], 1)
        self.assertEqual(second["published"], 0)
        self.assertEqual(second["duplicates"], 1)
        self.assertEqual(len(self.sent), 1)

    def test_malformed_record_fails_only_itself_in_mixed_batch(self):
        bad = {"messageId": "msg-bad", "eventSource": "aws:sqs", "eventSourceARN": "wrong", "body": "{}"}
        good = intervention_record("msg-good")

        result = process_batch([bad, good], CONFIG, self.store, self._send, clock=lambda: 1_000)

        self.assertEqual(result["batchItemFailures"], [{"itemIdentifier": "msg-bad"}])
        self.assertEqual(result["published"], 1)
        self.assertEqual(len(self.sent), 1)

    def test_sns_failure_returns_all_claimed_records_for_retry(self):
        records = [intervention_record("msg-1"), intervention_record("msg-2")]

        def failing_send(_topic, _payload):
            raise RuntimeError("SNS error")

        result = process_batch(records, CONFIG, self.store, failing_send, clock=lambda: 1_000)

        self.assertEqual(
            result["batchItemFailures"],
            [{"itemIdentifier": "msg-1"}, {"itemIdentifier": "msg-2"}],
        )
        self.assertEqual(result["published"], 0)


if __name__ == "__main__":
    unittest.main()
