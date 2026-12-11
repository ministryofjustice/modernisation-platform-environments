# Manual Intervention & Exception Pipeline

> **Status:** Proposed design — not yet deployed or enabled in any environment.

This component closes the operational exception path for the Integration Hub Managed File Transfer (MFT) service by emitting canonical `FileManualInterventionRequired.v1` events onto the `integration-hub-file-transfer` EventBridge bus and delivering cadenced, anti-flooding triage summaries to operators in Slack via AWS Chatbot (Amazon Q Developer in chat applications).

It runs in `eu-west-2` in its own Terraform state within the file-transfer AWS account, following the same component boundaries as [`push-to-s3`](../push-to-s3/README.md), [`push-to-sftp`](../push-to-sftp/README.md), [`push-to-s3-with-hosted-pickup`](../push-to-s3-with-hosted-pickup/README.md), and [`pull-from-presigned-url`](../pull-from-presigned-url/README.md).

---

## 1. Where It Fits in the File Transfer Service

Existing lifecycle movers and delivery executors already publish canonical events onto the `integration-hub-file-transfer` custom EventBridge bus. No changes to existing movers or delivery executors are required.

```text
                        EXISTING FILE TRANSFER SERVICE
┌────────────────────────────────────────────────────────────────────────────┐
│                                                                            │
│  Upload (SFTP/FTPS/Web/API)                                                │
│     │                                                                      │
│     ▼                                                                      │
│  [incoming S3] ─► FileReceived.v1 ─► STAGE Lambda ─► [processing S3]       │
│                                                           │                │
│                                                    GuardDuty Scan          │
│                                                           │                │
│                                              FileScanResultRecorded.v1     │
│                                                           │                │
│                                                      ROUTE Lambda          │
│                                         ┌─────────────────┼─────────────┐  │
│                                         ▼                 ▼             ▼  │
│                                   [clean S3]      [investigation S3] [quarantine S3]
│                                   route="clean"   route="investigation"  route="quarantine"
│                                         │                 │             │  │
│                                         ▼                 │     (Security event,
│                                   Dispatcher              │      NOT manual
│                          FileActionExecutionRequested.v1  │      intervention)
│                                         │                 │                │
│                                         ▼                 │                │
│                         Delivery Executors                │                │
│                     (push-to-s3 / push-to-sftp /          │                │
│                      hosted-pickup)                       │                │
│                        │                 │                │                │
│              status="succeeded"    status="failed"        │                │
│                                    (via DLQ reporter)     │                │
│                                          │                │                │
└──────────────────────────────────────────┼────────────────┼────────────────┘
                                           │                │
                    FileActionExecutionCompleted.v1    FileRouted.v1
                       (status = "failed")         (route = "investigation")
                                           │                │
                                           ▼                ▼
                    ┌──────────────────────────────────────────────┐
                    │     NEW: manual-intervention/ component      │
                    │  (separate Terraform state, same AWS acct)   │
                    │                                              │
                    │  1. Emits FileManualInterventionRequired.v1  │
                    │  2. Batches & notifies operators in Slack    │
                    │  3. Alarms to PagerDuty on pipeline faults   │
                    └──────────────────────────────────────────────┘
```

### Why `quarantine` (`THREATS_FOUND`) is kept separate

- Malware detections routed to `quarantine` are **security events**, not operational recovery items — quarantined objects must never be recovered or delivered downstream.
- The canonical schema [`FileManualInterventionRequired.v1.json`](../schemas/FileManualInterventionRequired.v1.json) intentionally omits a quarantine `reasonCode`.
- Malware detections remain on the security alerting path (GuardDuty findings → Security Hub / dedicated security alerting) so security incidents are not conflated with operational triage.

---

## 2. Internal Component Architecture

The component separates **canonical event emission** (Stage 1) from **cadenced operator notification** (Stage 2) via the custom EventBridge bus. This keeps `FileManualInterventionRequired.v1` a first-class, archived, replayable service event that other consumers can subscribe to independently.

```text
STAGE 1: EXCEPTION DETECTION & CANONICAL EVENT EMISSION
=======================================================
Custom EventBridge Bus (integration-hub-file-transfer)
  ├── Rule 1: FileRouted.v1 (detail.data.route = ["investigation"])
  └── Rule 2: FileActionExecutionCompleted.v1 (detail.data.status = ["failed"])
        │
        ▼ (on failure ──► eventbridge-ingest-dlq)
  Encrypted SNS Topic (ingest)
        │ (on failure ──► sns-ingest-dlq)
        ▼
  Encrypted SQS Queue (ingest) ──► (after 5 retries ──► processing-ingest-dlq)
        │  batch_size = 10, ReportBatchItemFailures
        ▼
  Emitter Lambda (Python 3.14, arm64)
        ├─ Validates upstream event contract
        ├─ Claims idempotency key in DynamoDB (14-day TTL)
        ├─ Maps upstream event ──► FileManualInterventionRequired.v1
        ├─ Publishes FileManualInterventionRequired.v1 to Custom EventBridge Bus
        └─ Marks record EMITTED + emits CloudWatch metric ManualInterventionRequired

                          │
                          ▼
STAGE 2: CADENCED OPERATOR NOTIFICATION (ANTI-FLOODING)
=======================================================
Custom EventBridge Bus (integration-hub-file-transfer)
  └── Rule 3: FileManualInterventionRequired.v1
        │
        ▼ (on failure ──► eventbridge-notify-dlq)
  Encrypted SNS Topic (notify-ingest)
        │ (on failure ──► sns-notify-dlq)
        ▼
  Encrypted SQS Queue (notify) ──► (after 5 retries ──► processing-notify-dlq)
        │  batch_size = 25, maximum_batching_window_in_seconds = 120–300,
        │  maximum_concurrency = 1, ReportBatchItemFailures
        ▼
  Operator Notifier Lambda (Python 3.14, arm64)
        ├─ Deduplicates each event in DynamoDB
        ├─ Groups newly claimed events by reasonCode
        ├─ Formats ONE AWS Chatbot custom notification summary (URL-encoded keys)
        └─ Publishes to Encrypted SNS Topic (slack-output)
                │
                ▼
          AWS Chatbot (modernisation-platform-terraform-aws-chatbot)
          (Deny * guardrail policy — notifications only, no AWS commands)
                │
                ▼
          Operator Slack Channel (e.g. #integration-hub-alerts)
```

---

## 3. End-to-End Flows

### Flow A — Inconclusive Malware Scan (`investigation` route)
1. GuardDuty returns `UNSUPPORTED`, `ACCESS_DENIED`, or `FAILED` for an object in `processing`.
2. `ROUTE` moves the object to the `investigation` bucket and emits `FileRouted.v1` with `route = "investigation"`.
3. **Rule 1** routes the event via SNS → SQS to the **Emitter Lambda**.
4. The Emitter Lambda claims `emit#<sha256(idempotencyKey)>` in DynamoDB, maps `scanResultStatus` to `reasonCode`, and publishes `FileManualInterventionRequired.v1` to the custom bus with `causationId` set to the `FileRouted.v1` event ID.
5. **Rule 3** routes `FileManualInterventionRequired.v1` to the **Notifier SQS queue**, where it waits up to the batching window to coalesce with any other exceptions before posting one Slack summary highlighting the **7-day production expiry** on the `investigation` bucket.

### Flow B — Exhausted Delivery Failure (`ACTION_FAILED`)
1. A clean file fails all retries in `push-to-s3`, `push-to-sftp`, or `push-to-s3-with-hosted-pickup`.
2. That component's DLQ reporter emits `FileActionExecutionCompleted.v1` with `status = "failed"` and `failure = { code, message, retryable: false }`.
3. **Rule 2** routes the event to the **Emitter Lambda**, which claims `emit#<sha256(idempotencyKey)>` and publishes `FileManualInterventionRequired.v1` with `reasonCode = "ACTION_FAILED"`, preserving `actionExecutionId` and pointing `object` at the `clean` bucket version (**1-day expiry**).
4. **Rule 3** batches the event into the next Slack summary. The delivery component's existing `DeliveryFailed` CloudWatch → PagerDuty alarm continues to act as the primary paging signal.

### Flow C — Burst / Mass Failure Protection
When a downstream outage causes a burst of failures (for example, 80 files failing within 2 minutes):
- Stage 1 still emits all 80 canonical `FileManualInterventionRequired.v1` events so the EventBridge archive and audit trail remain complete and accurate.
- Stage 2 coalesces them via SQS (`batch_size = 25`, `maximum_batching_window_in_seconds = 300`, `maximum_concurrency = 1`), reducing 80 individual alerts to 3–4 compact summaries.
- `ReportBatchItemFailures` retries only failed records while DynamoDB deduplication prevents duplicate Slack posts.

---

## 4. Event Contracts & Data Model

### Upstream → `FileManualInterventionRequired.v1` Mapping

Strictly validated against [`../schemas/FileManualInterventionRequired.v1.json`](../schemas/FileManualInterventionRequired.v1.json) (`additionalProperties: false`):

| Target Field | From `FileRouted.v1` (`investigation`) | From `FileActionExecutionCompleted.v1` (`failed`) |
|---|---|---|
| `metadata.correlationId` | `detail.metadata.correlationId` | `detail.metadata.correlationId` |
| `metadata.causationId` | upstream event `id` | upstream event `id` |
| `metadata.idempotencyKey` | `manual-intervention:<fileId>` | `manual-intervention:<actionExecutionId>` |
| `data.fileId` | `detail.data.fileId` | `detail.data.fileId` |
| `data.object` | `detail.data.destinationObject` (`investigation`) | `detail.data.object` (`clean`) |
| `data.actionExecutionId` | *(omitted)* | `detail.data.actionExecutionId` |
| `data.reasonCode` | `UNSUPPORTED` → `UNSUPPORTED_SCAN_RESULT`; `FAILED` / `ACCESS_DENIED` → `PROCESSING_ERROR` | `ACTION_FAILED` |
| `data.description` | Sanitised scan-routing summary | Sanitised failure code summary (no raw stack traces) |
| `data.requiredAt` | UTC ISO-8601 timestamp | UTC ISO-8601 timestamp |

### DynamoDB Idempotency Table
- Billing: `PAY_PER_REQUEST`, KMS-encrypted, point-in-time recovery enabled, deletion protection enabled.
- Partition key `id`:
  - Stage 1: `emit#<sha256(idempotencyKey)>`
  - Stage 2: `notify#<sha256(idempotencyKey)>`
- Attributes: `status` (`IN_PROGRESS` → `EMITTED` / `SENT`), `leaseUntil` (`now + 960`), `expiresAt` (14-day TTL).
- Matches the conditional lease/claim pattern in [`pull-from-presigned-url/lambda/notifier/worker.py`](../pull-from-presigned-url/lambda/notifier/worker.py).

---

## 5. Slack Format & Security Guardrails

Notifications use the AWS Chatbot custom notification schema (`version: "1.0"`, `source: "custom"`, `enableCustomActions: false`) with a `Deny *` guardrail IAM policy (no AWS commands from Slack, no incoming webhooks):

```text
Title: Manual intervention required (6 files)
Description:
  ACTION_FAILED: 4 | UNSUPPORTED_SCAN_RESULT: 2
  Window: 2026-12-11T09:15:00Z to 2026-12-11T09:19:40Z

  Affected files (URL-encoded):
  • [ACTION_FAILED] dms1981%2Freport-01.csv (fileId: 3f4e3d7a-..., execution: b1d4e7c2-..., clean bucket — 1d retention)
  • [UNSUPPORTED_SCAN_RESULT] example%2Farchive.7z (fileId: 9a1c2b3d-..., investigation bucket — 7d retention)
  • ...and 4 more

Next steps:
  • Search CloudWatch logs by fileId or actionExecutionId before bucket lifecycle expiry.
  • Follow the File Transfer Service operations guide for investigation and recovery.
```

### Invariants & Guardrails
- **No sensitive content:** Never include file contents, credentials, private configuration, or raw SDK exception messages in events, logs, or Slack messages.
- **Injection safety:** URL-encode user-controlled object keys/filenames so they cannot inject Slack mentions (`@channel`, `@here`) or links.
- **Bounded message size:** Cap listed filenames (5–10 entries + `...and N more`) to remain within AWS Chatbot payload limits.
- **Truthful outcomes:** Publishing to SNS confirms SNS accepted the summary, not that Slack rendered it. Processing is at-least-once; consumers must deduplicate on `idempotencyKey`.

---

## 6. Observability & Alarms

- Encrypted DLQs at each transport boundary (`eventbridge`, `sns`, `processing`) for both stages, with 14-day retention and high-priority CloudWatch visible-message alarms wired to the parent account's PagerDuty SNS topics.
- Lambda `Errors`, `Throttles`, near-timeout `Duration`, record-failure log metric filters, and SQS `ApproximateAgeOfOldestMessage` alarms (> 15 minutes).
- `ManualInterventionRequired` custom CloudWatch metric dimensioned by `reasonCode` for operational dashboards and trend tracking.

---

## 7. Planned File Layout & Deployment Prerequisites

```text
terraform/environments/integration-hub-file-transfer/manual-intervention/
├── README.md
├── versions.tf
├── locals-manual-intervention.tf
├── locals-cloudwatch.tf
├── kms-keys.tf
├── dynamodb.tf
├── eventbridge.tf
├── sns.tf
├── sqs.tf
├── lambda.tf
├── slack.tf
├── cloudwatch.tf
├── outputs.tf
└── lambda/
    ├── emitter/
    │   ├── handler.py
    │   ├── worker.py
    │   └── tests/
    └── notifier/
        ├── handler.py
        ├── worker.py
        └── tests/
```

### Modernisation Platform Prerequisites Before First Deploy
1. **Platform-managed files (`platform_*.tf` and `networking.auto.tfvars.json`):** Provisioned/managed via the Modernisation Platform new-component bootstrap process (do not hand-edit `platform_*.tf`).
2. **GitHub Actions workflow matrix (`.github/workflows/`):** Add `manual-intervention` to the `integration-hub-file-transfer` plan/apply workflow matrix so CI plans and deploys the component.
3. **One-time AWS Chatbot Slack OAuth:** Connect each target AWS account (`development`, `test`, `preproduction`, `production`) to the Justice Digital Slack workspace in Amazon Q Developer in chat applications before enabling Slack output.
