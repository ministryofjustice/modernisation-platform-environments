from datetime import datetime, timezone, timedelta
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import Mock

from test_worker import CONFIG, DATA, NOW, SECRET, REVISION, record
from worker import process

sys.path.insert(0, str(Path(__file__).resolve().parents[4] / "lambda/file-action-execution-requested-adapter"))
import dispatcher
from pickup_decision import configure_pickup


class DispatchContractTests(unittest.TestCase):
    def exercise(self, topic, uploaded, current_revision=REVISION, retry=False):
        secret = {"ARN": SECRET, "VersionId": "version1", "SecretString": json.dumps({
            "action": None, "pickup_recipient_id": "products", "notifications": {"slack": None},
            "failure_notifications": {"slack": "sender-team"}})}
        configuration = dispatcher.parse_dispatch_configuration(secret)
        routed = dispatcher.RoutedFile("event", "route:clean", "correlation", DATA["fileId"], DATA["object"])
        now = datetime.fromtimestamp(NOW, timezone.utc)
        db, ssm, decisions = Mock(), Mock(), Mock()
        parameter = {"Value": json.dumps({"recipient": "products", "topic": topic, "secret": SECRET}), "LastModifiedDate": REVISION}
        ssm.get_parameter.return_value = {"Parameter": parameter}
        db.get_item.return_value = {"Item": {k: {"S": v} for k, v in {
            "received_at": uploaded.isoformat(), "file_id": routed.file_id, "source_key": DATA["object"]["key"],
            "source_bucket": "incoming"}.items()}}
        original = configuration
        configuration, _ = configure_pickup(original, routed, parameter_name="/products", ssm=ssm, db=db,
                                         table="decisions", stage_table="workflow", incoming_bucket="incoming", now=now, ttl=600)
        item = db.put_item.call_args.kwargs["Item"]
        if retry:
            class AlreadyPinned(Exception):
                response = {"Item": item}
            db.exceptions.ConditionalCheckFailedException = AlreadyPinned
            db.put_item.side_effect = AlreadyPinned()
            parameter.update(Value=json.dumps({"recipient": "products", "secret": SECRET, "topic": None}),
                             LastModifiedDate=current_revision)
            configuration, _ = configure_pickup(original, routed, parameter_name="/products", ssm=ssm, db=db,
                                                 table="decisions", stage_table="workflow", incoming_bucket="incoming", now=now, ttl=600)
        data = dispatcher.build_requested_event_detail(routed, configuration, now)["data"]
        decisions.get_item.return_value = {"Item": {"expiration": item["expiration"]["N"], "decision": item["decision"]["S"]}}
        secrets = Mock()
        secrets.get_secret_value.side_effect = [secret]
        retainer = Mock()
        retainer.prepare.return_value = {"bucket": "pickup", "key": "products/execution/test.txt"}
        send = Mock()
        outcome = process(record(data), CONFIG, Mock(), secrets, send, lambda: NOW, retainer, decisions=decisions,
                          read_preference=lambda name: {**parameter, "LastModifiedDate": current_revision})
        decisions.get_item.assert_called_once_with(Key={"id": item["id"]["S"]}, ConsistentRead=True)
        retainer.prepare.assert_called_once()
        return data["notifications"], outcome, send.call_count

    def test_new_upload_follows_preference_not_stale_secret(self):
        new_upload = REVISION + timedelta(seconds=1)
        self.assertEqual(self.exercise("slack-topic", new_upload), (["slack"], "published", 1))
        self.assertEqual(self.exercise(None, new_upload), ([], "retained", 0))

    def test_upload_before_change_or_retry_after_reenable_is_not_announced(self):
        self.assertEqual(self.exercise("slack-topic", REVISION), ([], "retained", 0))
        self.assertEqual(self.exercise("slack-topic", REVISION + timedelta(seconds=1),
                                       REVISION + timedelta(seconds=2)), (["slack"], "retained", 0))

    def test_dispatch_retry_after_removal_reuses_first_decision(self):
        self.assertEqual(self.exercise("slack-topic", REVISION + timedelta(seconds=1),
                                       REVISION + timedelta(seconds=2), retry=True), (["slack"], "retained", 0))

    def test_legacy_object_destination_is_rejected_by_dispatcher(self):
        with self.assertRaises(ValueError):
            dispatcher.parse_dispatch_configuration({"ARN": SECRET, "VersionId": "version1", "SecretString": json.dumps({
                "action": None, "notifications": {"slack": {"type": "authenticated-pickup", "recipient": "products"}}})})
