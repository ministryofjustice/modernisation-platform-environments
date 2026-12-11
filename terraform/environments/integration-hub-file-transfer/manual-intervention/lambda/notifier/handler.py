import json
import os

import boto3
from botocore.config import Config
from worker import Store, process_batch

CONFIG = json.loads(os.environ["CONFIG"])
AWS_CONFIG = Config(connect_timeout=3, read_timeout=5, retries={"max_attempts": 2})
SNS = boto3.client("sns", config=AWS_CONFIG)
STORE = Store(boto3.resource("dynamodb", config=AWS_CONFIG).Table(os.environ["IDEMPOTENCY_TABLE"]))


def publish_notification(topic_arn, payload):
    SNS.publish(TopicArn=topic_arn, Message=json.dumps(payload))


def lambda_handler(event, context):
    result = process_batch(event.get("Records", []), CONFIG, STORE, send=publish_notification)
    outcome = "failed" if result["failed"] else ("published" if result["published"] else "duplicate")
    print(
        json.dumps(
            {
                "outcome": outcome,
                "published": result["published"],
                "duplicates": result["duplicates"],
                "failed": result["failed"],
            }
        )
    )
    return {"batchItemFailures": result["batchItemFailures"]}
