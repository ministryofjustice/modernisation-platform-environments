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

### Sender failure alerts

These are messages for the team that **sent** the file, separate from PagerDuty
and from the recipient's “ready to collect” message. An opted-in sender is
notified when MFT confirms a file has moved to quarantine or investigation, or
when delivery fails after retries are exhausted. A delay or missing pickup
message does not trigger an alert.

The sender should quote the **MFT support reference** in `#ask-integration-hub`.
The message does not include the filename, scan result, technical error or a
pickup link. See the [notification settings and rollout steps](./modules/file-dispatch-configuration/README.md#notifications).

**Check:** after configuring the route, use a fresh clean upload
to confirm the recipient gets the usual pickup notice. For a fresh test transfer
with a confirmed quarantine outcome, check that the sender's configured channel
gets the support reference and no pickup link. Check Slack itself: an SNS
publication confirms that AWS accepted the message, not that Slack displayed it.

### **Impact of an outage:**

At present no impact as the service is under development.

### **Recovery objectives (RTO/RPO):**

- **RTO:** about 2 hours. This is the time to rebuild the service from Terraform and restore the secrets that are set by hand.
- **RPO:** minimal. The service holds files only while they are in transit, and senders keep their copy until delivery is confirmed. If a bucket or region fails, files in flight may need to be sent again.

### **File size limits:**

Files up to roughly 300–500 GB should transfer in one go. Above that, the `stage` and `route` Lambdas can hit their 900-second timeout part way through the copy.

Files over 1,000 GiB are rejected before copying starts (`MULTIPART_PART_SIZE_BYTES` is 1 GiB and `MULTIPART_MAX_PARTS` is 1000).

If a transfer times out:

1. Find the failed event in the `stage` or `route` DLQ. Use the CloudWatch logs and the DynamoDB workflow table to confirm it was a timeout, and note the object key and `VersionId`.
2. Check the workflow item. A timed-out item stays in `MULTIPART_CREATED` with its `multipart_upload_id` saved. Confirm the source version still exists (in `incoming` for `stage`, `processing` for `route`).
3. Extract the original EventBridge event from the DLQ message body and invoke the corresponding `stage` or `route` Lambda with that event unchanged, not an SQS envelope. These Lambda DLQs do not support SQS redrive back to the function. The copy carries on from the remaining parts, as long as the S3 lifecycle rule has not already aborted the upload.
4. If the file is over 1,000 GiB, or the upload or source object expires before it finishes, ask the sender to split the file and resend it. The [operations guide](https://user-guide.integration-hub.service.justice.gov.uk/file-transfer-service/operations/) has the full process.
5. Delete the DLQ message only once you have confirmed what happened to the transfer.

Do not clear idempotency records or skip malware scanning to force a transfer through.

### **Onboarding checklist:**

Before a partner goes live:

- Check the transfer identity, source prefixes, IP allow-lists and credentials are set up. Record any secrets entered by hand in 1Password.
- Check the dispatch configuration is deployed and the downstream delivery is authorised for the partner's prefix.
- Upload a non-sensitive test file to the partner's real prefix and confirm it arrives end to end: upload, scan, routing and delivery or notification.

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

Object access to processing, quarantine, investigation and clean storage is
restricted to the pipeline and configured delivery roles. The bucket policies
permit same-account SSO roles to list quarantine and investigation, subject to
their IAM and organisation policies, but deny them object access.
There is no standing investigation or break-glass object role: manual object
access requires an approved, audited bucket-policy change and the necessary
IAM and KMS permissions. Check retention before arranging access.

The clean-bucket policy uses the shared dispatch configuration to identify
SFTP delivery roles exactly; deploy the parent state before the SFTP component
when adding a route. The S3 and hosted-pickup delivery role prefixes are scoped
to the account and environment; their IAM policies still restrict source
prefixes. Protect the ability to create or alter matching roles and policies.
Review the parent Terraform plan for the five bucket-policy state moves and
confirm TLS and incoming API upload permissions remain present before applying.

See the [push-to-sftp component](./push-to-sftp/README.md) for SFTP deployment prerequisites, credentials and delivery recovery boundaries.

### **How to trigger the deploy workflow for Lambda changes:**

The Lambda code under `lambda/` is packaged by Terraform (`lambda.tf`), so it only deploys through the `integration-hub-file-transfer` workflow.

For push and pull request events, the workflow only includes `root` in its plan/apply matrix when a file directly in this folder changes. Changes under `lambda/` or `schemas/` alone do not include `root`, so they would not deploy the Lambda code.

When you change Lambda code, also update the date below so the workflow runs and deploys the new code:

Lambda last changed: 2026-12-22
