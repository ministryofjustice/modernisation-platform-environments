import json
import os

import boto3
from botocore.config import Config
from worker import MANUAL_INTERVENTION_DETAIL_TYPE, SOURCE, Store, process_batch

CONFIG = json.loads(os.environ["CONFIG"])
AWS_CONFIG = Config(connect_timeout=3, read_timeout=5, retries={"max_attempts": 2})
EVENTS = boto3.client("events", config=AWS_CONFIG)
STORE = Store(boto3.resource("dynamodb", config=AWS_CONFIG).Table(os.environ["IDEMPOTENCY_TABLE"]))


def publish_event(event_bus_name, detail):
    response = EVENTS.put_events(
        Entries=[
            {
                "EventBusName": event_bus_name,
                "Source": SOURCE,
                "DetailType": MANUAL_INTERVENTION_DETAIL_TYPE,
                "Detail": json.dumps(detail, separators=(",", ":")),
            }
        ]
    )
    entries = response.get("Entries", [])
    if int(response.get("FailedEntryCount", 0)) or len(entries) != 1 or entries[0].get("ErrorCode"):
        raise RuntimeError("EventBridge rejected manual intervention event")


def lambda_handler(event, context):
    return process_batch(
        event.get("Records", []),
        CONFIG,
        STORE,
        publish=publish_event,
        remaining_time_ms=context.get_remaining_time_in_millis,
        log=lambda entry: print(json.dumps(entry)),
    )
