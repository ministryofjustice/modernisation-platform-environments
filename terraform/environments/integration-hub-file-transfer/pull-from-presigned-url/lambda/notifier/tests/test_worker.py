import copy
import json
import unittest
from datetime import datetime, timezone
from functools import partial
from unittest.mock import Mock, patch
from worker import InvalidNotification, Store, message, process
from retention import Retainer

NOW = 1790762400
SECRET = "arn:aws:secretsmanager:eu-west-2:123456789012:secret:dispatch-abcdef"
CONFIG = {"account": "123456789012", "queue_arn": "queue", "topic_arn": "topic",
          "clean_bucket": "clean", "portal_url": "https://web.development.file-transfer.service.justice.gov.uk",
          "pickup_bucket": "pickup", "pickup_kms_key": "key", "routes": {SECRET: {"prefix": "products-poc/uploads/", "recipient_id": "products",
                               "notification_topic_arn": "slack-topic", "preference_parameter": "/products"}}}
DATA = {"actionExecutionId": "8f2f1df5-a54d-4852-be34-a75781f80418",
        "fileId": "8f2f1df5-a54d-4852-be34-a75781f80419", "requestedAt": "2026-09-30T10:00:00Z",
        "notifications": ["slack"], "configurationReference": {"secretArn": SECRET, "secretVersionId": "version1"},
        "object": {"bucket": "clean", "key": "products-poc/uploads/test.txt", "versionId": "object-v1", "sizeBytes": 5}}


def record(data=None):
    event = {"source": "uk.gov.justice.service.managed-file-transfer", "account": CONFIG["account"],
             "region": "eu-west-2", "detail-type": "FileActionExecutionRequested.v1", "detail": {"data": data or copy.deepcopy(DATA)}}
    return {"eventSource": "aws:sqs", "eventSourceARN": "queue", "messageId": "message1",
            "body": json.dumps({"Type": "Notification", "TopicArn": "topic", "Message": json.dumps(event)})}

REVISION = datetime.fromtimestamp(NOW - 100, timezone.utc)
process = partial(process, read_preference=lambda name: {
    "Value": json.dumps({"recipient": "products", "topic": "slack-topic", "secret": SECRET}),
    "LastModifiedDate": REVISION, "Version": 1,
})

class WorkerTests(unittest.TestCase):
    def setUp(self):
        self.store = Mock()
        self.store.claim.return_value = True
        self.store.pending_completion.return_value = None
        self.secrets = Mock()
        self.secrets.get_secret_value.side_effect = [
            {"SecretString": json.dumps({"notifications": {"slack": "products"}})}]
        self.send = Mock()
        self.retainer = Mock()
        self.retainer.prepare.return_value = {"bucket": "pickup", "key": "products/execution/test.txt"}
        self.decisions = Mock()
        self.pin()

    def pin(self, action=None, topic="slack-topic", legacy=False):
        decision = {"file": DATA["fileId"], "object": DATA["object"], "secret": SECRET,
                    "version": "version1", "recipient": "products", "action": action, "topic": topic}
        decision.update({"revision": REVISION.isoformat()} if legacy else
                        {"preference_version": 1, "received_at": datetime.fromtimestamp(NOW - 1, timezone.utc).isoformat()})
        self.decisions.get_item.return_value = {"Item": {"expiration": NOW + 86400, "decision": json.dumps(decision)}}

    def run_record(self, rec=None, config=None):
        return process(rec or record(), config or CONFIG, self.store, self.secrets, self.send, lambda: NOW, self.retainer,
                       decisions=self.decisions)

    def test_sends_only_portal_link_and_reads_exact_dispatch_version(self):
        self.assertEqual(self.run_record(), "published")
        self.assertEqual(self.secrets.get_secret_value.call_args_list[0].kwargs,
                         {"SecretId": SECRET, "VersionId": "version1"})
        payload = self.send.call_args.args[1]
        self.assertIn(CONFIG["portal_url"], payload["content"]["description"])
        self.assertEqual(self.send.call_args.args[0], "slack-topic")
        self.assertEqual(self.secrets.get_secret_value.call_count, 1)
        self.assertEqual(payload["source"], "custom")
        self.assertEqual(payload["version"], "1.0")
        self.assertIn("Pickup path (URL-encoded): products/execution/test.txt", payload["content"]["description"])
        self.retainer.prepare.assert_called_once()
        self.assertNotIn("X-Amz", json.dumps(payload))
        self.assertNotIn("credential", json.dumps(payload))
        self.store.complete.assert_called_once()

    def test_receipt_from_previous_dispatcher_still_uses_its_pinned_revision(self):
        self.pin(legacy=True)
        self.assertEqual(self.run_record(), "published")

    def test_untrusted_objects_rejected_before_secret_read(self):
        for change in ({"bucket": "quarantine"}, {"bucket": "investigation"}, {"versionId": ""}, {"versionId": "null"}, {"versionId": 1},
                       {"key": "products-poc/uploads-other/test.txt"}, {"key": "another-client/test.txt"}):
            with self.subTest(change=change):
                data = copy.deepcopy(DATA); data["object"].update(change)
                with self.assertRaises(InvalidNotification): self.run_record(record(data))
        self.secrets.get_secret_value.assert_not_called()
        self.send.assert_not_called()

    def test_retains_without_slack_and_reports_pickup_completion(self):
        data = dict(DATA, notifications=[], action={"name": "pull-from-presigned-url"})
        self.secrets.get_secret_value.side_effect = [{"SecretString": json.dumps({
            "pickup_recipient_id": "products", "action": None, "notifications": {"slack": None},
        })}]
        config = copy.deepcopy(CONFIG)
        config["routes"][SECRET]["notification_topic_arn"] = None
        complete = Mock()
        self.pin("pull-from-presigned-url", None)
        result = process(record(data), config, self.store, self.secrets, self.send, lambda: NOW,
                         self.retainer, complete, decisions=self.decisions)
        self.assertEqual(result, "retained")
        self.retainer.prepare.assert_called_once()
        self.send.assert_not_called()
        complete.assert_called_once()
        self.store.mark_ready.assert_called_once()

    def test_unnotified_pickup_requires_pinned_recipient_to_match(self):
        data = dict(DATA, notifications=[], action={"name": "pull-from-presigned-url"})
        for recipient in (None, "different-recipient"):
            with self.subTest(recipient=recipient):
                self.secrets.get_secret_value.side_effect = [{"SecretString": json.dumps({
                    "pickup_recipient_id": recipient, "notifications": {},
                })}]
                with self.assertRaises(InvalidNotification):
                    self.run_record(record(data))
        self.retainer.prepare.assert_not_called()
        self.send.assert_not_called()

    def test_pickup_beside_another_action_retains_without_claiming_its_completion(self):
        action = {"name": "push-to-s3"}
        data = dict(DATA, notifications=[], action=action)
        self.secrets.get_secret_value.side_effect = [{"SecretString": json.dumps({
            "pickup_recipient_id": "products", "action": action, "notifications": {},
        })}]
        complete = Mock()
        self.pin("push-to-s3", None)
        result = process(record(data), CONFIG, self.store, self.secrets, self.send, lambda: NOW,
                         self.retainer, complete, decisions=self.decisions)
        self.assertEqual(result, "retained")
        self.retainer.prepare.assert_called_once()
        self.send.assert_not_called()
        complete.assert_not_called()

    def test_delivery_action_without_pinned_pickup_is_not_a_pickup_request(self):
        action = {"name": "push-to-s3"}
        self.secrets.get_secret_value.side_effect = [{"SecretString": json.dumps({
            "action": action, "notifications": {},
        })}]
        self.assertEqual(self.run_record(record(dict(DATA, action=action, notifications=[]))), "not-requested")
        self.retainer.prepare.assert_not_called()
        self.send.assert_not_called()

    def test_failed_copy_does_not_notify(self):
        self.retainer.prepare.side_effect = RuntimeError("Copy failed")
        with self.assertRaises(RuntimeError): self.run_record()
        self.send.assert_not_called()
        self.store.complete.assert_not_called()

    def test_settings_outage_leaves_copy_available_and_retry_does_not_copy_again(self):
        s3, table = Mock(), Mock()
        table.get_item.return_value = {}
        s3.head_object.return_value = {"ContentLength": DATA["object"]["sizeBytes"]}
        s3.copy_object.return_value = {"VersionId": "pickup-v1"}
        retainer = Retainer(s3, table, "pickup", "kms")
        self.secrets.get_secret_value.side_effect = None
        self.secrets.get_secret_value.return_value = {"SecretString": '{"notifications":{"slack":"products"}}'}

        def unavailable(name):
            table.put_item.assert_called_once()
            raise TimeoutError("SSM unavailable")

        args = (record(), CONFIG, self.store, self.secrets, self.send)
        with self.assertRaises(TimeoutError):
            process(*args, lambda: NOW, retainer, decisions=self.decisions, read_preference=unavailable)
        retained = table.put_item.call_args.kwargs["Item"]
        self.assertEqual(retained["recipientId"], "products")
        self.assertEqual(retained["source"], DATA["object"])
        self.send.assert_not_called()
        self.store.complete.assert_not_called()

        table.get_item.return_value = {"Item": retained}
        self.assertEqual(process(*args, lambda: NOW + 961, retainer, decisions=self.decisions), "published")
        s3.copy_object.assert_called_once()
        self.send.assert_called_once()

    def test_removed_or_reassigned_topic_still_retains_without_sending(self):
        for topic in (None, "different-channel"):
            with self.subTest(topic=topic):
                self.setUp()
                config = copy.deepcopy(CONFIG)
                config["routes"][SECRET]["notification_topic_arn"] = topic
                self.assertEqual(self.run_record(config=config), "retained")
                self.retainer.prepare.assert_called_once()
                self.send.assert_not_called()

    def test_missing_or_mismatched_decision_cannot_publish(self):
        data = copy.deepcopy(DATA)
        data["object"]["versionId"] = "another-version"
        with self.assertRaisesRegex(InvalidNotification, "does not match"):
            self.run_record(record(data))
        self.decisions.get_item.return_value = {}
        self.secrets.get_secret_value.side_effect = [{"SecretString": '{"notifications":{"slack":"products"}}'}]
        with self.assertRaisesRegex(InvalidNotification, "Missing"):
            self.run_record()
        self.retainer.prepare.assert_not_called()
        self.send.assert_not_called()

    def test_unknown_secret_rejected(self):
        data = copy.deepcopy(DATA); data["configurationReference"]["secretArn"] = SECRET + "-other"
        with self.assertRaises(InvalidNotification): self.run_record(record(data))
        self.secrets.get_secret_value.assert_not_called()

    def test_wrong_recipient_rejected(self):
        self.secrets.get_secret_value.side_effect = [{"SecretString": json.dumps({"notifications": {"slack": "other"}})}]
        with self.assertRaises(InvalidNotification): self.run_record()
        self.store.claim.assert_not_called()

    def test_duplicate_not_sent_twice(self):
        self.store.claim.return_value = False
        self.assertEqual(self.run_record(), "duplicate")
        self.send.assert_not_called()
        self.assertEqual(self.secrets.get_secret_value.call_count, 1)

    def test_stale_event_not_sent(self):
        data = copy.deepcopy(DATA); data["requestedAt"] = "2026-09-28T10:00:00Z"
        self.assertEqual(self.run_record(record(data)), "expired")
        self.secrets.get_secret_value.assert_not_called()

    def test_future_event_rejected(self):
        data = copy.deepcopy(DATA); data["requestedAt"] = "2026-10-30T10:00:00Z"
        with self.assertRaises(InvalidNotification): self.run_record(record(data))

    def test_sender_failure_does_not_mark_sent(self):
        self.send.side_effect = TimeoutError()
        with self.assertRaises(TimeoutError): self.run_record()
        self.store.complete.assert_not_called()

    def test_wrong_transport_rejected(self):
        rec = record(); rec["eventSourceARN"] = "other"
        with self.assertRaises(InvalidNotification): self.run_record(rec)
        rec = record(); envelope = json.loads(rec["body"]); envelope["TopicArn"] = "other"; rec["body"] = json.dumps(envelope)
        with self.assertRaises(InvalidNotification): self.run_record(rec)
        self.secrets.get_secret_value.assert_not_called()

    def test_wrong_account_and_event_type_rejected(self):
        for field,value in [("account","other"),("detail-type","FileRouted.v1"),("source","other"),("region","us-east-1")]:
            rec=record(); envelope=json.loads(rec["body"]); event=json.loads(envelope["Message"])
            event[field]=value; envelope["Message"]=json.dumps(event); rec["body"]=json.dumps(envelope)
            with self.assertRaises(InvalidNotification): self.run_record(rec)

    def test_portal_cannot_be_overridden_to_attacker_host(self):
        config=copy.deepcopy(CONFIG); config["portal_url"]="https://evil.invalid/"
        with self.assertRaises(InvalidNotification): self.run_record(config=config)

    def test_notification_shows_pickup_path_without_storage_details(self):
        key = "products-poc-slack-test/execution-hash/file.txt"
        bucket = "integration-hub-file-transfer-pickup-development-346568122691"
        payload = message(DATA, CONFIG["portal_url"], {"bucket": bucket, "key": key})
        description = payload["content"]["description"]
        self.assertEqual(description, f"File (URL-encoded): file.txt\nPickup path (URL-encoded): {key}\n<{CONFIG['portal_url']}|Open file-transfer pickup>")
        self.assertNotIn(bucket, description)
        self.assertNotIn("s3://", description)

    def test_filename_cannot_inject_slack_markup(self):
        key = "products-poc/uploads/<https://evil.invalid|click> <!channel> `name` &test"
        payload = message(DATA, CONFIG["portal_url"], {"bucket": "pickup", "key": key})
        description = payload["content"]["description"]
        self.assertNotIn("<!channel>", description)
        self.assertNotIn("<https://evil.invalid", description)
        self.assertIn("%3C%21channel%3E", description)
        from urllib.parse import unquote
        self.assertEqual(unquote(description.split("Pickup path (URL-encoded): ", 1)[1].split("\n", 1)[0]), key)
        self.assertFalse(payload["metadata"]["enableCustomActions"])

    def test_emits_completion_event_after_slack_notification(self):
        complete = Mock()
        ticks = iter([NOW, NOW + 120])
        result = process(record(), CONFIG, self.store, self.secrets, self.send, lambda: next(ticks), self.retainer, complete=complete, decisions=self.decisions)
        self.assertEqual(result, "published")
        complete.assert_called_once()
        detail = complete.call_args.args[0]
        self.assertEqual(detail["data"]["fileId"], DATA["fileId"])
        self.assertEqual(detail["data"]["actionExecutionId"], DATA["actionExecutionId"])
        self.assertEqual(detail["data"]["actionDefinitionId"], "pull-from-presigned-url")
        self.assertEqual(detail["data"]["status"], "succeeded")
        self.assertEqual(detail["data"]["completedAt"], "2026-09-30T10:02:00Z")
        self.assertEqual(detail["data"]["result"], {"pattern": "pull-from-presigned-url"})
        self.assertEqual(detail["metadata"]["idempotencyKey"], f"action-complete:{DATA['actionExecutionId']}")
        self.store.mark_ready.assert_called_once()
        self.store.complete.assert_called_once()

    def test_skips_completion_event_when_dispatch_also_has_delivery_action(self):
        complete = Mock()
        data = copy.deepcopy(DATA)
        data["action"] = {"name": "push-to-s3"}
        self.pin("push-to-s3")
        result = process(record(data), CONFIG, self.store, self.secrets, self.send, lambda: NOW, self.retainer, complete=complete, decisions=self.decisions)
        self.assertEqual(result, "published")
        self.send.assert_called_once()
        complete.assert_not_called()
        self.store.mark_ready.assert_not_called()
        self.store.complete.assert_called_once()

    def test_retries_pending_completion_even_after_12h_expiry_without_resending_slack(self):
        complete = Mock()
        data = copy.deepcopy(DATA)
        data["requestedAt"] = "2026-09-28T10:00:00Z"
        self.store.pending_completion.return_value = "2026-09-28T21:59:00Z"
        result = process(record(data), CONFIG, self.store, self.secrets, self.send, lambda: NOW, self.retainer, complete=complete, decisions=self.decisions)
        self.assertEqual(result, "completion-resumed")
        self.send.assert_not_called()
        self.retainer.prepare.assert_not_called()
        complete.assert_called_once()
        self.assertEqual(complete.call_args.args[0]["data"]["completedAt"], "2026-09-28T21:59:00Z")
        self.store.complete.assert_called_once()

    def test_store_retries_in_progress_but_acknowledges_sent(self):
        class ConditionalError(Exception):
            response={"Error":{"Code":"ConditionalCheckFailedException"}}
        table=Mock(); table.put_item.side_effect=ConditionalError()
        table.get_item.return_value={"Item":{"status":"IN_PROGRESS"}}
        with self.assertRaises(RuntimeError): Store(table).claim("key", NOW)
        table.get_item.return_value={"Item":{"status":"SENT"}}
        self.assertFalse(Store(table).claim("key",NOW))
        self.assertTrue(table.get_item.call_args.kwargs["ConsistentRead"])

class HandlerTests(unittest.TestCase):
    def test_partial_batch_failure_and_no_secret_in_logs(self):
        import importlib.util
        import io
        from contextlib import redirect_stdout
        from pathlib import Path
        import sys
        boto = Mock()
        with patch.dict(sys.modules, {"boto3": boto, "botocore": Mock(), "botocore.config": Mock()}), patch.dict(
                "os.environ", {"CONFIG": json.dumps(CONFIG), "IDEMPOTENCY_TABLE": "test", "DISPATCH_RECEIPTS": "adapter"}):
            spec=importlib.util.spec_from_file_location("notifier_test_handler",Path(__file__).parents[1]/"handler.py")
            handler=importlib.util.module_from_spec(spec);spec.loader.exec_module(handler)
        payload = message(DATA, CONFIG["portal_url"], {"bucket": "pickup", "key": "products/test.txt"})
        handler.publish_notification("slack-topic", payload)
        handler.SNS.publish.assert_called_once_with(TopicArn="slack-topic", Message=json.dumps(payload))
        output=io.StringIO()
        with patch.object(handler,"process",side_effect=["published",RuntimeError("SECRET")]), redirect_stdout(output):
            result=handler.lambda_handler({"Records":[{"messageId":"ok"},{"messageId":"retry"}]},Mock())
        self.assertEqual(result,{"batchItemFailures":[{"itemIdentifier":"retry"}]})
        self.assertNotIn("SECRET",output.getvalue())
