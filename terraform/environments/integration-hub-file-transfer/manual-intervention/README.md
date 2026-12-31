# Manual intervention

This component implements the Integration Hub `manual-intervention` exception pipeline in a separate Terraform state in the same AWS account as the parent file-transfer component. It operates only in `eu-west-2`.

## Architecture

One shared pipeline handles investigation routes and terminal delivery failures from the existing `integration-hub-file-transfer` custom EventBridge bus without modifying existing movers or delivery executors:

1. Two EventBridge rules on the existing `integration-hub-file-transfer` custom bus select `FileRouted.v1` events where `detail.data.route` is `investigation`, and `FileActionExecutionCompleted.v1` events where `detail.data.status` is `failed`.
2. EventBridge delivers matched events directly to an encrypted SQS queue (whose queue policy restricts `sqs:SendMessage` to those two rule ARNs and the current AWS account), with a dedicated encrypted SQS DLQ for exhausted EventBridge deliveries.
3. The processing queue has its own encrypted SQS DLQ and invokes one Python 3.14 (`arm64`) emitter Lambda function with partial batch responses (`ReportBatchItemFailures`), one record per invocation, a 60-second timeout, a 360-second visibility timeout and a maximum receive count of five; the mapping caps concurrency at two and has no batching window. Lambda has no reserved concurrency.
4. Lambda validates the upstream EventBridge envelope and schema fields, claims a conditional lease in DynamoDB, maps the event to `FileManualInterventionRequired.v1`, publishes it directly to the `integration-hub-file-transfer` custom bus, and marks the DynamoDB record `EMITTED`.

The emitter logs structured JSON outcomes (`emitted`, `duplicate`, `ignored`, `failed`) without file contents, credentials or raw SDK exception messages.
CloudWatch log metric filters turn `emitted` outcomes into `ManualInterventionRequired` (dimensioned by `ReasonCode`) and `failed` outcomes into `EmitterRecordFailures`, even when Lambda returns HTTP 200 for partial batch responses.
CloudWatch publishes alarm transitions to the parent component's encrypted PagerDuty SNS topics in the same account, and OK transitions for all alarms except the investigation manual-intervention alarms.
Resolve investigation PagerDuty incidents after triage, not when the metric goes quiet.

Because `FileManualInterventionRequired.v1` is published to the shared custom bus, future consumers (such as a batched Slack or Teams notifier) can subscribe to it independently without changing this component.

The Lambda is not attached to a VPC because it uses public AWS service endpoints and does not need access to a private network.

## Event and retry contract

Emitted events conform strictly to [`../schemas/FileManualInterventionRequired.v1.json`](../schemas/FileManualInterventionRequired.v1.json):

- `FileRouted.v1` (`route = "investigation"`): maps `UNSUPPORTED` to `UNSUPPORTED_SCAN_RESULT`, and `FAILED` or `ACCESS_DENIED` to `PROCESSING_ERROR`; sets `idempotencyKey` to `manual-intervention:<fileId>`, `causationId` to the upstream event ID, and `object` to `destinationObject` in the `investigation` bucket.
- `FileActionExecutionCompleted.v1` (`status = "failed"`): maps to `ACTION_FAILED`; sets `idempotencyKey` to `manual-intervention:<actionExecutionId>`, preserves `actionExecutionId`, sets `causationId` to the upstream event ID, and points `object` at the `clean` bucket version. Only a sanitised failure code is included in `description`.
- `clean` routes, `quarantine` routes (`THREATS_FOUND`) and `succeeded` completions are ignored. Quarantine detections are security events rather than operational recovery items and remain on the security alerting path.

DynamoDB records are keyed by `emit#<sha256(idempotencyKey)>`, use a 120-second `IN_PROGRESS` lease (longer than the 60-second Lambda timeout and shorter than the 360-second SQS visibility timeout), and carry a 14-day TTL (`expiresAt`).
TTL removal is asynchronous; once removed, a replayed event can be emitted again.
If EventBridge accepts a publication but the subsequent DynamoDB `EMITTED` update fails, a retry after lease expiry may republish the same event detail; downstream consumers must deduplicate using `detail.metadata.idempotencyKey`.

The parent `clean` bucket expires objects after one day in development, test and production, while the `investigation` bucket expires objects after seven days in production and one day in development and test. Preproduction currently configures no S3 lifecycle expiry rules in `../locals-s3.tf`. Triage before lifecycle expiry where lifecycle rules apply. Inspecting an object requires an approved, audited bucket-policy change and the necessary IAM and KMS permissions; there is no standing investigator object-access role.

## Names and isolation

Shared resources use the predictable base name:

```text
integration-hub-file-transfer-manual-intervention
```

The Lambda execution role can only read from its own ingest SQS queue, use the component KMS key, read and write its own DynamoDB idempotency table, and call `events:PutEvents` on the `integration-hub-file-transfer` custom bus. It has no S3 or Secrets Manager permissions and cannot read file contents.

## Dead-letter operations

The component provisions two encrypted SQS DLQs (`ingest-eventbridge-dlq` and `ingest-dlq`) with 14-day retention and a visible-message backlog alarm on each.
It also alarms on emitter `Errors`, `Throttles`, near-timeout `Duration`, `EmitterRecordFailures`, ingest queue `ApproximateAgeOfOldestMessage` (> 15 minutes), and `ManualInterventionRequired` for the two investigation reason codes (`investigation-unsupported-scan` and `investigation-processing-error`).

In production, DLQ backlogs and investigation manual-intervention alarms are high priority (`pagerduty-high-priority`, `#integration-hub-high-priority-alerts`); emitter errors, throttles, duration, record failures and queue age are low priority (`pagerduty-low-priority`, `#integration-hub-low-priority-alerts`).
Outside production, only high-priority alarms notify, via `pagerduty-low-priority` (`#integration-hub-low-priority-alerts`).

PagerDuty paging for `ACTION_FAILED` remains owned by each delivery component's existing `delivery-failed` alarm to avoid duplicate incidents, while `ManualInterventionRequired` (`ReasonCode = ACTION_FAILED`) is still recorded for dashboards.
Investigation alarms have no OK action because a quiet metric does not mean the stuck file has been resolved; PagerDuty's existing auto-resolve timeout still applies.
Inspect DLQ messages before redriving them — malformed or unrecognised envelopes should be investigated rather than redriven.

## Deployment order

1. Deploy the parent `integration-hub-file-transfer` state first. This creates the custom EventBridge bus, logs KMS key alias, and PagerDuty SNS topics.
2. Ensure the Modernisation Platform-managed files (`platform_*.tf` and `networking.auto.tfvars.json`) are present for this component; do not hand-edit `platform_*.tf`.
3. Deploy this `manual-intervention` state via the `integration-hub-file-transfer` GitHub Actions workflow, which discovers the component automatically via `reusable_terraform_components_strategy.yml`.
4. Validate in `development` with a non-sensitive `investigation` event or password-protected test zip and confirm the `FileManualInterventionRequired.v1` event on the bus, DynamoDB `EMITTED` item, and PagerDuty alarm transition.

Removing a parent resource before this state will make metadata lookup fail. Destroy or update this child state first when decommissioning the component.

## Local validation

The emitter Lambda package is built from `lambda/emitter` using Python 3.14 standard-library dependencies only.

Run from the repository root without contacting AWS:

```shell
terraform fmt -check -recursive terraform/environments/integration-hub-file-transfer/manual-intervention
PYTHONPATH=terraform/environments/integration-hub-file-transfer/manual-intervention/lambda/emitter \
  python3 -m unittest discover -s terraform/environments/integration-hub-file-transfer/manual-intervention/lambda/emitter/tests -v
```

These commands make no AWS calls. Do not run `terraform init`, `terraform validate`, `terraform plan`, or `terraform apply` as part of local component validation.
