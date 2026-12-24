import importlib
import hashlib
import json
import os
import sys
import unittest
from datetime import datetime, timezone
from types import SimpleNamespace
from unittest.mock import MagicMock, patch


INCOMING_BUCKET = "integration-hub-file-transfer-development-incoming"


class FakeLogger:
    def __init__(self, **_kwargs):
        pass

    def info(self, *_args, **_kwargs):
        return None

    def exception(self, *_args, **_kwargs):
        return None

    def inject_lambda_context(self, **_kwargs):
        return lambda function: function


class FakeIdempotencyConfig:
    def __init__(self, **kwargs):
        self.options = kwargs


class FakeIdempotencyItemNotFoundError(Exception):
    pass


LEGACY_IDEMPOTENCY_CACHE = {}


class FakePersistenceLayer:
    def __init__(self, **_kwargs):
        self.configured_config = None
        self.configured_prefix = None

    def configure(self, config=None, key_prefix=None):
        self.configured_config = config
        self.configured_prefix = key_prefix

    def get_record(self, data):
        event_id = data.get("id")
        if event_id not in LEGACY_IDEMPOTENCY_CACHE:
            raise FakeIdempotencyItemNotFoundError(event_id)
        return LEGACY_IDEMPOTENCY_CACHE[event_id]


IDEMPOTENCY_CACHE = {}


def fake_idempotent(**_kwargs):
    def decorator(function):
        def wrapped(event, context):
            detail = event.get("detail") or {}
            bucket = (detail.get("bucket") or {}).get("name")
            obj = detail.get("object") or {}
            key = obj.get("key")
            version_id = obj.get("version-id")
            cache_key = (bucket, key, version_id) if (bucket and key and version_id) else None
            if cache_key is not None and cache_key in IDEMPOTENCY_CACHE:
                return IDEMPOTENCY_CACHE[cache_key]

            result = function(event, context)
            if cache_key is not None:
                IDEMPOTENCY_CACHE[cache_key] = result
            return result

        return wrapped

    return decorator


class FileReceivedAdapterTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.events_client = MagicMock()
        cls.dynamodb_client = MagicMock()
        cls.s3_client = MagicMock()
        boto3 = MagicMock()
        boto3.client.side_effect = lambda service: {
            "dynamodb": cls.dynamodb_client,
            "events": cls.events_client,
            "s3": cls.s3_client,
        }[service]

        powertools = SimpleNamespace(Logger=FakeLogger)
        powertools_idempotency = SimpleNamespace(
            DynamoDBPersistenceLayer=FakePersistenceLayer,
            IdempotencyConfig=FakeIdempotencyConfig,
            idempotent=fake_idempotent,
        )
        powertools_idempotency_exceptions = SimpleNamespace(
            IdempotencyItemNotFoundError=FakeIdempotencyItemNotFoundError,
        )
        cls.modules_patch = patch.dict(
            sys.modules,
            {
                "aws_lambda_powertools": powertools,
                "aws_lambda_powertools.utilities.idempotency": powertools_idempotency,
                "aws_lambda_powertools.utilities.idempotency.exceptions": powertools_idempotency_exceptions,
                "boto3": boto3,
            },
        )
        cls.modules_patch.start()
        os.environ["EVENT_BUS_ARN"] = "arn:aws:events:eu-west-2:123456789012:event-bus/file-transfer"
        os.environ["IDEMPOTENCY_EXPIRY_SECONDS"] = "2592000"
        os.environ["IDEMPOTENCY_TABLE"] = "file-transfer-idempotency"
        os.environ["INCOMING_BUCKET_NAME"] = INCOMING_BUCKET
        os.environ["WORKFLOW_IDEMPOTENCY_TABLE"] = "workflow-idempotency"
        cls.adapter = importlib.import_module("lambda_function")

    @classmethod
    def tearDownClass(cls):
        cls.modules_patch.stop()

    def setUp(self):
        IDEMPOTENCY_CACHE.clear()
        LEGACY_IDEMPOTENCY_CACHE.clear()
        self.events_client.reset_mock()
        self.dynamodb_client.reset_mock()
        self.dynamodb_client.get_item.return_value = {}
        self.s3_client.reset_mock()
        self.s3_client.head_object.side_effect = None
        self.s3_client.head_object.return_value = {"Metadata": {}}
        self.events_client.put_events.return_value = {
            "FailedEntryCount": 0,
            "Entries": [{"EventId": "canonical-event-id"}],
        }
        self.event = {
            "version": "0",
            "id": "7d9f4e4c-0e0f-4a5b-8b4e-4ab1f28fd1d1",
            "detail-type": "Object Created",
            "source": "aws.s3",
            "account": "123456789012",
            "time": "2026-07-10T14:00:00Z",
            "region": "eu-west-2",
            "detail": {
                "bucket": {"name": INCOMING_BUCKET},
                "object": {
                    "key": "example/report.csv",
                    "size": 4096,
                    "version-id": "3Lg...",
                },
            },
        }

    def test_publishes_file_received_event(self):
        result = self.adapter.lambda_handler(self.event, None)

        entry = self.events_client.put_events.call_args.kwargs["Entries"][0]
        detail = json.loads(entry["Detail"])
        expected_file_id = self.adapter._file_id(
            INCOMING_BUCKET, "example/report.csv", "3Lg..."
        )
        self.assertEqual(entry["DetailType"], "FileReceived.v1")
        self.assertEqual(
            entry["Source"], "uk.gov.justice.service.managed-file-transfer"
        )
        self.assertEqual(detail["data"]["fileId"], expected_file_id)
        self.assertEqual(detail["metadata"]["correlationId"], expected_file_id)
        self.assertEqual(
            detail["metadata"]["idempotencyKey"],
            f"{INCOMING_BUCKET}:example/report.csv:3Lg...",
        )
        self.assertEqual(detail["data"]["object"]["sizeBytes"], 4096)
        self.assertEqual(detail["data"]["provenance"], {"ingressMethod": "s3"})
        self.assertEqual(entry["Time"], datetime(2026, 7, 10, 14, tzinfo=timezone.utc))
        self.assertEqual(result, {"eventId": "canonical-event-id"})

    def test_populates_api_provenance_from_object_metadata(self):
        self.s3_client.head_object.return_value = {
            "Metadata": {
                "transfer-ticket": "9a1b2c3d-4e5f-6789-abcd-ef0123456789",
                "client-id": "products-poc",
            }
        }

        self.adapter.lambda_handler(self.event, None)

        self.s3_client.head_object.assert_called_once_with(
            Bucket=INCOMING_BUCKET,
            Key="example/report.csv",
            VersionId="3Lg...",
        )
        entry = self.events_client.put_events.call_args.kwargs["Entries"][0]
        detail = json.loads(entry["Detail"])
        self.assertEqual(
            detail["data"]["provenance"],
            {
                "ingressMethod": "api",
                "transferTicket": "9a1b2c3d-4e5f-6789-abcd-ef0123456789",
                "clientId": "products-poc",
            },
        )

    def test_raises_when_head_object_fails(self):
        self.s3_client.head_object.side_effect = RuntimeError("AccessDenied")

        with self.assertRaisesRegex(RuntimeError, "AccessDenied"):
            self.adapter.lambda_handler(self.event, None)

        self.events_client.put_events.assert_not_called()

    def test_identical_event_reuses_stable_identifiers(self):
        first_result = self.adapter.lambda_handler(self.event, None)
        second_result = self.adapter.lambda_handler(self.event, None)

        self.assertEqual(first_result, second_result)
        self.events_client.put_events.assert_called_once()

    def test_same_object_version_has_stable_identity_across_notifications(self):
        first_detail = self.adapter._build_detail(self.event)
        self.event["id"] = "a-new-native-event-id"
        second_detail = self.adapter._build_detail(self.event)

        self.assertEqual(first_detail["data"]["fileId"], second_detail["data"]["fileId"])
        self.assertEqual(
            first_detail["metadata"]["correlationId"],
            second_detail["metadata"]["correlationId"],
        )

    def test_duplicate_notification_with_new_event_id_skips_head_object_after_deletion(self):
        first_result = self.adapter.lambda_handler(self.event, None)
        self.s3_client.head_object.side_effect = RuntimeError("404 Not Found")
        duplicate_event = dict(self.event, id="a-new-native-event-id")

        second_result = self.adapter.lambda_handler(duplicate_event, None)

        self.assertEqual(first_result, second_result)
        self.s3_client.head_object.assert_called_once()
        self.events_client.put_events.assert_called_once()

    def test_reuses_completed_legacy_event_id_record_without_reading_s3(self):
        LEGACY_IDEMPOTENCY_CACHE[self.event["id"]] = SimpleNamespace(
            status="COMPLETED",
            is_expired=False,
            response_json_as_dict=lambda: {"eventId": "legacy-canonical-event-id"},
        )
        self.s3_client.head_object.side_effect = RuntimeError("404 Not Found")

        result = self.adapter.lambda_handler(self.event, None)

        self.assertEqual(result, {"eventId": "legacy-canonical-event-id"})
        self.s3_client.head_object.assert_not_called()
        self.events_client.put_events.assert_not_called()

    def test_skips_head_object_and_publish_when_stage_already_completed(self):
        self.dynamodb_client.get_item.return_value = {
            "Item": {"status": {"S": "COMPLETED"}}
        }
        self.s3_client.head_object.side_effect = RuntimeError("404 Not Found")

        result = self.adapter.lambda_handler(self.event, None)

        self.assertEqual(result, {"eventId": None, "alreadyStaged": True})
        self.s3_client.head_object.assert_not_called()
        self.events_client.put_events.assert_not_called()

    def test_configures_object_version_as_required_idempotency_key(self):
        self.assertEqual(
            self.adapter.idempotency_config.options["event_key_jmespath"],
            '[detail.bucket.name, detail.object.key, detail.object."version-id"]',
        )
        self.assertEqual(
            self.adapter.idempotency_config.options["payload_validation_jmespath"],
            '[source, "detail-type", detail.bucket.name, detail.object.key, detail.object."version-id", detail.object.size]',
        )
        self.assertTrue(
            self.adapter.idempotency_config.options["raise_on_no_idempotency_key"]
        )
        self.assertEqual(
            self.adapter.idempotency_config.options["expires_after_seconds"],
            2592000,
        )

    def test_rejects_event_for_another_bucket(self):
        self.event["detail"]["bucket"]["name"] = "another-bucket"

        with self.assertRaisesRegex(ValueError, "configured incoming bucket"):
            self.adapter.lambda_handler(self.event, None)

        self.events_client.put_events.assert_not_called()

    def test_rejects_wrong_source(self):
        self.event["source"] = "aws.guardduty"

        with self.assertRaisesRegex(ValueError, "source must be aws.s3"):
            self.adapter.lambda_handler(self.event, None)

        self.events_client.put_events.assert_not_called()

    def test_rejects_wrong_detail_type(self):
        self.event["detail-type"] = "Object Deleted"

        with self.assertRaisesRegex(ValueError, "detail-type must be Object Created"):
            self.adapter.lambda_handler(self.event, None)

        self.events_client.put_events.assert_not_called()

    def test_rejects_missing_object_version(self):
        del self.event["detail"]["object"]["version-id"]

        with self.assertRaisesRegex(ValueError, "detail.object.version-id"):
            self.adapter.lambda_handler(self.event, None)

        self.events_client.put_events.assert_not_called()

    def test_rejects_missing_object_size(self):
        del self.event["detail"]["object"]["size"]

        with self.assertRaisesRegex(ValueError, "detail.object.size"):
            self.adapter.lambda_handler(self.event, None)

        self.events_client.put_events.assert_not_called()

    def test_raises_when_put_events_reports_failure(self):
        self.events_client.put_events.return_value = {
            "FailedEntryCount": 1,
            "Entries": [{"ErrorCode": "InternalFailure", "ErrorMessage": "failed"}],
        }

        with self.assertRaisesRegex(RuntimeError, "Failed to publish"):
            self.adapter.lambda_handler(self.event, None)


if __name__ == "__main__":
    unittest.main()