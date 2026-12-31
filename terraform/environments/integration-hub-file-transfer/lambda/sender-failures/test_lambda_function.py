import json
import unittest
from datetime import datetime
from functools import partial
from unittest.mock import Mock

from botocore.exceptions import ClientError
from lambda_function import notice, publish_once, sender_topic


class SenderFailureTests(unittest.TestCase):
    def setUp(self):
        self.obj = {"bucket": "dev-quarantine", "key": "sender/sftp/report.csv", "versionId": "v1"}
        self.data = {"fileId": "2e07f1c1-fe34-42a3-b7cd-7edd25f137fe", "destinationObject": self.obj,
                     "route": "quarantine", "scanResultStatus": "THREATS_FOUND", "sourceDeleted": True}
        self.event = {"source": "uk.gov.justice.service.managed-file-transfer", "region": "eu-west-2",
                      "account": "123", "time": "2026-01-01T00:00:00Z", "detail-type": "FileRouted.v1",
                      "detail": {"data": self.data, "metadata": {"correlationId": self.data["fileId"],
                                "idempotencyKey": "route:quarantine:dev-quarantine:sender/sftp/report.csv:v1"}}}
        self.workflow, self.ssm = Mock(), Mock()
        self.receipt = {"file_id": self.data["fileId"], "source_key": self.obj["key"],
                        "source_bucket": "dev-incoming", "received_at": "2025-12-31T12:00:00Z"}
        self.workflow.get_item.return_value = {"Item": self.receipt}
        self.target = {"secret": "arn:route", "recipient": "products-test", "topic": "sender-team"}
        self.parameter = {"Value": json.dumps({"sender/sftp/": self.target}),
                          "LastModifiedDate": datetime.fromisoformat("2025-12-01T00:00:00Z")}
        self.preference = {"Value": "sender-team", "LastModifiedDate": self.parameter["LastModifiedDate"]}
        self.preferences = {"sender/sftp/": "/dev/preference"}
        self.ssm.get_parameter.side_effect = lambda Name: {"Parameter": {
            "/dev/sender": self.parameter, "/dev/preference": self.preference,
        }[Name]}
        self.secret = {"SecretString": json.dumps({"notifications": {"slack": "pickup-team"},
                                                   "failure_notifications": {"slack": "products-test"}}),
                       "ARN": "arn:route", "VersionId": "1", "CreatedDate": self.parameter["LastModifiedDate"]}
        self.secrets = Mock()
        self.secrets.get_secret_value.return_value = self.secret
        self.metadata = {"VersionIdsToStages": {"1": ["AWSCURRENT"]},
                         "LastChangedDate": self.secret["CreatedDate"]}
        self.secrets.describe_secret.return_value = self.metadata
        resolver = partial(sender_topic, parameters={"sender": "/dev/sender"}, preferences=self.preferences, ssm=self.ssm,
                           secrets=self.secrets, secret_prefix="mft/dispatch/",
                           workflow=self.workflow, incoming_bucket="dev-incoming", now=1767225600)
        self.config = dict(account="123", region="eu-west-2", bucket_prefix="dev-", now=1767225600,
                           resolve_topic=resolver)

    def test_selects_sender_channel_not_pickup_channel(self):
        topic, message = notice(self.event, **self.config)
        self.assertEqual(topic, "sender-team")
        self.assertEqual(message["content"]["title"], "We could not complete your file transfer")
        description = message["content"]["description"]
        self.assertIn("<https://slack.com/app_redirect?team=T02DYEB3A&channel=ask-integration-hub|Contact Integration Hub>", description)
        self.assertNotIn("report.csv", json.dumps(message))
        self.assertNotIn("Operator-only diagnostic", json.dumps(message))
        self.assertIn(self.data["fileId"], message["content"]["description"])
        self.ssm.get_parameter.assert_any_call(Name="/dev/sender")
        self.assertEqual(self.workflow.get_item.call_args.kwargs["Key"],
                         {"concurrencyId": self.data["fileId"], "operation": "STAGE"})
        self.obj["key"] = "sender/other/report.csv"
        self.assertIsNone(notice(self.event, **self.config))
        self.obj["key"] = "other/report.csv"
        self.assertIsNone(notice(self.event, **self.config))

    def test_unsubscribed_manual_intervention_reason_does_not_notify(self):
        self.event["detail-type"] = "FileManualInterventionRequired.v1"
        self.data.update(reasonCode="INVESTIGATION_REQUIRED", object=self.obj)
        with self.assertRaisesRegex(ValueError, "Unexpected manual intervention reason"):
            notice(self.event, **self.config)
        self.ssm.get_parameter.assert_not_called()

    def test_delayed_first_failure_never_goes_to_reassigned_channel(self):
        self.preference.update(Value="new-team",
                              LastModifiedDate=datetime.fromisoformat("2025-12-31T18:00:00Z"))
        self.assertIsNone(notice(self.event, **self.config))
        # The failure is recent in both cases; only the original landing time changes.
        self.receipt["received_at"] = "2025-12-31T18:00:00Z"
        self.assertIsNone(notice(self.event, **self.config))
        self.receipt["received_at"] = "2025-12-31T18:00:01Z"
        self.assertEqual(notice(self.event, **self.config)[0], "new-team")

    def test_enables_without_editing_secret_and_does_not_fall_back_from_child(self):
        self.secret["SecretString"] = json.dumps({"notifications": {"slack": "products-test"}})
        self.assertEqual(notice(self.event, **self.config)[0], "sender-team")
        self.secret.update(ARN="arn:child", SecretString=json.dumps({"notifications": {},
                                                                     "failure_notifications": {"slack": "other"}}))
        self.assertIsNone(notice(self.event, **self.config))

    def test_removing_opted_out_child_does_not_notify_parent_for_older_upload(self):
        self.obj["key"] = self.receipt["source_key"] = "sender/sftp/private/report.csv"
        routes = {"sender/sftp/": self.target, "sender/sftp/private/": None}
        self.parameter["Value"] = json.dumps(routes)
        self.assertIsNone(notice(self.event, **self.config))
        self.secrets.get_secret_value.assert_not_called()

        del routes["sender/sftp/private/"]
        self.parameter.update(Value=json.dumps(routes),
                              LastModifiedDate=datetime.fromisoformat("2025-12-31T18:00:00Z"))
        self.assertIsNone(notice(self.event, **self.config))
        self.receipt["received_at"] = "2025-12-31T18:00:01Z"
        self.assertEqual(notice(self.event, **self.config)[0], "sender-team")

    def test_disabling_one_of_two_routes_sharing_a_channel_then_reenabling_it(self):
        sibling = "sender/other/"
        self.parameter["Value"] = json.dumps({"sender/sftp/": self.target, sibling: self.target})
        self.preferences[sibling] = self.preferences.pop("sender/sftp/")
        self.assertIsNone(notice(self.event, **self.config))
        self.obj["key"] = self.receipt["source_key"] = sibling + "report.csv"
        self.assertEqual(notice(self.event, **self.config)[0], "sender-team")

        self.obj["key"] = self.receipt["source_key"] = "sender/sftp/report.csv"
        self.preferences["sender/sftp/"] = "/dev/preference"
        self.preference["LastModifiedDate"] = datetime.fromisoformat("2025-12-31T18:00:00Z")
        self.assertIsNone(notice(self.event, **self.config))
        self.receipt["received_at"] = "2025-12-31T18:00:01Z"
        self.assertEqual(notice(self.event, **self.config)[0], "sender-team")

    def test_stale_secret_recipient_cannot_redirect_and_changed_secret_is_suppressed(self):
        self.secret["SecretString"] = json.dumps({"notifications": {"slack": "products-test"},
                                                  "failure_notifications": {"slack": "other"}})
        self.assertEqual(notice(self.event, **self.config)[0], "sender-team")
        self.secret.update(SecretString=json.dumps({"notifications": {}, "failure_notifications": {"slack": "products-test"}}),
                           CreatedDate=datetime.fromisoformat(self.receipt["received_at"]))
        self.assertIsNone(notice(self.event, **self.config))

    def test_missing_or_unrelated_receipt_cannot_authorise_notification(self):
        self.receipt["source_key"] = "other/report.csv"
        with self.assertRaisesRegex(ValueError, "original upload receipt"):
            notice(self.event, **self.config)
        self.workflow.get_item.return_value = {}
        with self.assertRaisesRegex(ValueError, "original upload receipt"):
            notice(self.event, **self.config)

    def test_promoted_old_version_cannot_authorise_an_earlier_upload(self):
        self.metadata["LastChangedDate"] = datetime.fromisoformat("2025-12-31T18:00:00Z")
        self.assertIsNone(notice(self.event, **self.config))
        self.receipt["received_at"] = "2025-12-31T18:00:01Z"
        self.assertEqual(notice(self.event, **self.config)[0], "sender-team")
        self.metadata["VersionIdsToStages"] = {"1": ["AWSPREVIOUS"], "2": ["AWSCURRENT"]}
        self.assertIsNone(notice(self.event, **self.config))

    def test_canonical_reasons_use_expected_bucket_and_hide_diagnostics(self):
        self.event["detail-type"] = "FileManualInterventionRequired.v1"
        self.event["detail"]["metadata"]["idempotencyKey"] = "manual-intervention:" + self.data["fileId"]
        self.data.update(object=self.obj, description="private error")
        for reason, bucket, title in (
            ("ACTION_FAILED", "clean", "There was a problem delivering your file"),
            ("PROCESSING_ERROR", "investigation", "We could not complete your file transfer"),
            ("UNSUPPORTED_SCAN_RESULT", "investigation", "We could not complete your file transfer"),
        ):
            self.obj["bucket"] = "dev-" + bucket
            self.data["reasonCode"] = reason
            _, message = notice(self.event, **self.config)
            self.assertEqual(message["content"]["title"], title)
            self.assertNotIn("private error", json.dumps(message))
            self.assertNotIn(reason, json.dumps(message))
        self.obj["bucket"] = "another-investigation"
        with self.assertRaises(ValueError):
            notice(self.event, **self.config)

    def test_original_investigation_and_delivery_events_cannot_also_notify(self):
        self.data.update(route="investigation", scanResultStatus="FAILED")
        with self.assertRaisesRegex(ValueError, "Not a confirmed quarantine"):
            notice(self.event, **self.config)
        self.event["detail-type"] = "FileActionExecutionCompleted.v1"
        self.data.update(status="failed", object=self.obj)
        with self.assertRaisesRegex(ValueError, "Unexpected failure event"):
            notice(self.event, **self.config)
        self.ssm.get_parameter.assert_not_called()

    def test_repeat_envelopes_deduplicate_by_producer_operation(self):
        _, first = notice(self.event, **self.config)
        self.event.update(id="new-envelope", time="2025-12-31T23:59:59Z")
        _, repeat = notice(self.event, **self.config)
        self.assertEqual(first["id"], repeat["id"])
        self.obj["versionId"] = "v2"
        self.event["detail"]["metadata"]["idempotencyKey"] = "route:quarantine:dev-quarantine:sender/sftp/report.csv:v2"
        _, other = notice(self.event, **self.config)
        self.assertNotEqual(first["id"], other["id"])

    def test_sent_record_suppresses_duplicate_and_timeout_does_not_mark_sent(self):
        topic, message = notice(self.event, **self.config)
        table, sns = Mock(), Mock()
        table.put_item.side_effect = ClientError({"Error": {"Code": "ConditionalCheckFailedException"}}, "PutItem")
        table.get_item.return_value = {"Item": {"sent": True}}
        self.assertEqual(publish_once(table, sns, topic, message, 100, "request"), "duplicate")
        sns.publish.assert_not_called()
        table.put_item.side_effect = None
        sns.publish.side_effect = TimeoutError()
        with self.assertRaises(TimeoutError):
            publish_once(table, sns, topic, message, 100, "request")
        table.update_item.assert_not_called()
        table.put_item.side_effect = ClientError({"Error": {"Code": "ConditionalCheckFailedException"}}, "PutItem")
        table.get_item.return_value = {"Item": {"owner": "request"}}
        with self.assertRaisesRegex(RuntimeError, "unconfirmed"):
            publish_once(table, sns, topic, message, 200, "retry")
        sns.publish.assert_called_once()

    def test_explicit_sns_throttle_marks_only_this_attempt_retryable(self):
        topic, message = notice(self.event, **self.config)
        table, sns = Mock(), Mock()
        sns.publish.side_effect = [ClientError({"Error": {"Code": "Throttled"}}, "Publish"), {}]
        with self.assertRaises(ClientError):
            publish_once(table, sns, topic, message, 100, "first")
        update = table.update_item.call_args.kwargs
        self.assertEqual(update["ExpressionAttributeValues"], {":true": True, ":owner": "first"})
        self.assertIn("#owner = :owner", update["ConditionExpression"])
        self.assertEqual(publish_once(table, sns, topic, message, 200, "retry"), "published")
        claim = table.put_item.call_args.kwargs
        self.assertIn("retryable = :true", claim["ConditionExpression"])
        self.assertNotIn("retryable", claim["Item"])
