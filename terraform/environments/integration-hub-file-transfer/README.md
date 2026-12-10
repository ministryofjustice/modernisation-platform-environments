# Service Runbook

<!-- This is a template that should be populated by the development team when moving to the modernisation platform, but also reviewed and kept up to date.
To ensure that people looking at your runbook can get the information they need quickly, your runbook should be short but clear. Throughout, only use acronyms if you’re confident that someone who has just been woken up at 3am would understand them. -->

_If you have any questions surrounding this page please post in the `#ask-integration-hub` channel._

## Mandatory Information

### **Last review date:**

2026-10-19

### **Description:**

A one-way managed file transfer service, provided by the Integration Hub, to all MOJ agencies.

### **Service URLs:**

- ftps.file-transfer.service.justice.gov.uk
- sftp.file-transfer.service.justice.gov.uk
- <https://web.file-transfer.service.justice.gov.uk>

### **Incident response hours:**

Office hours, usually 9am-5pm on week days

### **Incident contact details:**

_If you have an urgent issue with the service, please post in the `#ask-integration-hub` channel._

### **Service team contact:**

You can contact the Integration Hub team via the `#ask-integration-hub` channel on Slack.

### **Hosting environment:**

Modernisation Platform

## Optional

### **Other URLs:**

[Service documentation](https://user-guide.integration-hub.service.justice.gov.uk/file-transfer-service/)

### **Expected speed and frequency of releases:**

We expect to make regular changes until March 1st, 2027.

### **Automatic alerts:**

The [parent CloudWatch alarms](./locals-cloudwatch.tf), [push-to-s3](./push-to-s3/locals-cloudwatch.tf), [hosted pickup](./push-to-s3-with-hosted-pickup/locals-cloudwatch.tf) and [push-to-sftp](./push-to-sftp/locals-cloudwatch.tf) delivery alarms, and [presigned URL pickup alarms](./pull-from-presigned-url/locals-cloudwatch.tf) publish to encrypted SNS topics connected to PagerDuty. In production,
dead-letter backlogs and terminal delivery failures go to `#integration-hub-high-priority-alerts`; other delivery alarms go to `#integration-hub-low-priority-alerts`. Outside production, high-priority alarms go to the low-priority channel and low-priority alarms do not notify. Connected infrastructure alarms notify PagerDuty when they return to OK. Terminal delivery failure alarms do not send OK
notifications: a quiet metric does not mean the file was delivered, so resolve those PagerDuty incidents after investigation. Both PagerDuty services currently share the same member escalation policy; the channel names do not imply different paging cover or out-of-hours support.

### **Impact of an outage:**

At present no impact as the service is under development.

### **Recovery objectives (RTO/RPO):**

- **RTO:** approximately 2 hours to rebuild the service from Terraform and restore out-of-band secrets.
- **RPO:** minimal — files are held only transiently during transfer rather than as a system of record, and senders retain source files until delivery is confirmed. Any transfers in flight during a bucket or regional failure may need to be resubmitted.

### **File size limits:**

- **Practical single-invocation ceiling:** approximately 300–500 GB per file. The `stage` and `route` file-mover Lambdas (`lambda_stage` and `lambda_route`) have a 900-second execution timeout, which limits how much data their S3 multipart copy can transfer in one invocation.
- **Configured multipart limit:** 1,000 GiB (`MULTIPART_PART_SIZE_BYTES = 1 GiB`, `MULTIPART_MAX_PARTS = 1000`). Files above this limit are rejected by the file-mover before copying starts.
- **Manual recovery for timeouts:**
  1. Inspect the failed event in the `stage` or `route` dead-letter queue (DLQ), CloudWatch logs and the DynamoDB workflow table to confirm a 900-second timeout and identify the exact object key and `VersionId`.
  2. Check the DynamoDB workflow item status and confirm the source object version is still present (`incoming` for `stage`, `processing` for `route`). On a hard timeout, the item remains in `MULTIPART_CREATED` with `multipart_upload_id` saved, and replaying the DLQ event resumes by copying only the remaining parts—provided S3's lifecycle rule has not already aborted the incomplete multipart upload.
  3. Do not erase idempotency records or bypass malware scanning. If the file exceeds the 1,000 GiB limit, or cannot finish across retries before the multipart upload or source object expires, ask the sender to split the payload into smaller files and resubmit, or follow the operational recovery process in the [service guidance](https://user-guide.integration-hub.service.justice.gov.uk/file-transfer-service/operations/).
  4. Resolve or clear the DLQ message only after confirming the transfer outcome.

### **Onboarding checklist:**

Before a partner goes live:

- Confirm the partner's transfer identity, allowed source prefix(es), IP allow-lists and credentials are configured, and that any sensitive operator-entered secret values are recorded in 1Password.
- Confirm the dispatch configuration and downstream delivery component (where applicable) are deployed and authorised for the partner's prefix.
- Perform a test upload of a non-sensitive file to the partner's **real configured prefix** before go-live and confirm it completes end-to-end (ingestion, staging, malware scanning, routing, and downstream delivery or notification).

### **Out of hours response types:**

No out-of-hours support at present.

### **Consumers of this service:**

None yet; the service is still under development.

### **Services consumed by this:**

None yet; the service is still under development.

### **Restrictions on access:**

You must be a Ministry of Justice service. You may request access on behalf of a third party which needs to send files to you.

### **Inbound SFTP/FTPS client requirements:**

The AWS Transfer Family server is backed by Amazon S3 with upload-only permissions (`s3:ListBucket` and `s3:PutObject`). Sending clients must:

- Stream files sequentially over a single connection directly to the final filename. Multi-connection/parallel-chunk uploads, random-access writes and append operations are not supported by S3-backed Transfer Family.
- Disable temporary-file upload-and-rename staging (for example WinSCP's transfer-resume `.filepart` mode or `posix-rename@openssh.com`). Transfer Family does not support overwrite rename, upload-only users lack `s3:GetObject`/`s3:DeleteObject`, and closing a temporary file triggers immediate S3 `Object Created` ingestion before any rename.
- Disable post-upload `SETSTAT` (`chmod`/`chmtime`) attribute updates unless `set_stat_option = "ENABLE_NO_OP"` is enabled on the Transfer Family server.
- Note that if a client disconnects mid-upload without sending `CLOSE`, Transfer Family still commits the received bytes to S3 and logs `PARTIAL_CLOSE`; coordinate integrity checks (such as checksums or manifests) where truncated uploads must be detected.

### **How to resolve specific issues:**

See the [service guidance](https://user-guide.integration-hub.service.justice.gov.uk/file-transfer-service/operations/) for file investigations, dead-letter queue recovery, file action dispatch and user authentication troubleshooting. Keep detailed guidance in the user guide rather than duplicating it here.

See the [push-to-sftp component](./push-to-sftp/README.md) for SFTP deployment prerequisites, credentials and delivery recovery boundaries.

### **How to trigger the deploy workflow for Lambda changes:**

The Lambda code under `lambda/` is packaged by Terraform (`lambda.tf`), so it only deploys through the `integration-hub-file-transfer` workflow.

For push and pull request events, the workflow only includes `root` in its plan/apply matrix when a file directly in this folder changes. Changes under `lambda/` or `schemas/` alone do not include `root`, so they would not deploy the Lambda code.

When you change Lambda code, also update the date below so the workflow runs and deploys the new code:

Lambda last changed: 2026-10-14
