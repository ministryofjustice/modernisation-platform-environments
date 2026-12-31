"""Pin pickup routing before publishing a v1 dispatch request."""
import json
from dataclasses import replace
from datetime import datetime

from dispatcher import action_execution_id


def configure_pickup(configuration, routed, *, parameter_name, ssm, db, table, stage_table,
                     incoming_bucket, now, ttl):
    notifications = {k: v for k, v in configuration.notifications.items() if k != "slack"}
    if parameter_name is None:
        return configuration, None

    parameter = ssm.get_parameter(Name=parameter_name)["Parameter"]
    preference = json.loads(parameter["Value"])
    recipient, topic = preference["recipient"], preference["topic"]
    if (preference["secret"] != configuration.secret_arn or not isinstance(recipient, str) or not recipient
            or (topic is not None and (not isinstance(topic, str) or not topic))):
        raise ValueError("Invalid pickup preference")
    if configuration.pickup_recipient_id != recipient:
        raise ValueError("Pickup preference does not match the pinned dispatch recipient")
    stage = db.get_item(TableName=stage_table, ConsistentRead=True, Key={
        "concurrencyId": {"S": routed.correlation_id}, "operation": {"S": "STAGE"},
    })["Item"]
    obj = routed.destination_object
    if (stage["file_id"]["S"], stage["source_key"]["S"], stage["source_bucket"]["S"]) != (
            routed.file_id, obj["key"], incoming_bucket):
        raise ValueError("Pickup does not match original upload receipt")
    received = datetime.fromisoformat(stage["received_at"]["S"])
    if received.tzinfo is None or received > now:
        raise ValueError("Invalid pickup landing time")

    binding = {
        "file": routed.file_id, "object": obj, "secret": configuration.secret_arn,
        "version": configuration.secret_version_id, "recipient": recipient,
        "action": configuration.action_name or "pull-from-presigned-url",
    }
    decision = {**binding, "topic": topic if received > parameter["LastModifiedDate"] else None,
                "revision": parameter["LastModifiedDate"].isoformat()}
    key = "pickup-decision:" + action_execution_id(routed, configuration)
    try:
        db.put_item(TableName=table, Item={
            "id": {"S": key}, "decision": {"S": json.dumps(decision)},
            "expiration": {"N": str(int(now.timestamp()) + ttl)},
        }, ConditionExpression="attribute_not_exists(id)", ReturnValuesOnConditionCheckFailure="ALL_OLD")
    except db.exceptions.ConditionalCheckFailedException as exc:
        previous = exc.response["Item"]
        decision = json.loads(previous["decision"]["S"])
        if int(previous["expiration"]["N"]) <= now.timestamp() or any(decision[k] != v for k, v in binding.items()):
            raise ValueError("Conflicting or expired pickup decision") from exc
    if decision["topic"] is not None:
        notifications["slack"] = recipient
    return replace(configuration, notifications=notifications, action_name=binding["action"]), received
