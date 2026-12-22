# File Transfer Service runbook

Integration Hub runs a one-way file transfer service on the Modernisation Platform.
Ministry of Justice services can request access, including on behalf of a third
party sending them files. Each transfer concerns a specific uploaded object
version. The service scans the file before dispatching it to a delivery action
or making it available for pickup.

| Service information | Details |
| --- | --- |
| Team and incident contact | `#ask-integration-hub` on Slack |
| Incident response hours | Weekdays, usually 9am–5pm. There is no out-of-hours cover. |
| Service status | Under development, with no live consumers or reported live-service outage impact. Regular releases are expected until 1 March 2027. |
| Endpoints | `ftps.file-transfer.service.justice.gov.uk`, `sftp.file-transfer.service.justice.gov.uk` and the [web portal](https://web.file-transfer.service.justice.gov.uk) |
| Guidance | [Service documentation](https://user-guide.integration-hub.service.justice.gov.uk/file-transfer-service/) and [operations guide](https://user-guide.integration-hub.service.justice.gov.uk/file-transfer-service/operations/) |
| Last service review | 19 October 2026 |

## Onboarding a partner

1. Confirm the transfer identity, permitted source prefixes, IP allow-lists and
   credentials. Record manually provisioned secrets in 1Password.
2. Check the [dispatch configuration](modules/file-dispatch-configuration/README.md)
   for the partner's prefix and confirm the downstream component is authorised
   to deliver there. Decide separately who receives notifications and who can
   pick up files. Slack channel membership does not grant file access.
3. Upload a non-sensitive fixture to the partner's actual prefix. Verify the
   upload, scan, routing and expected result: a file at its destination or a
   pickup notice in the intended channel. For a route with failure notices,
   verify the message in Slack as well as the recorded failure outcome.

### SFTP and FTPS clients

The AWS Transfer Family server writes to S3 with upload-only permissions
(`s3:ListBucket` and `s3:PutObject`). Configure the sending client to:

- Write sequentially over one connection, directly to the final filename.
  Parallel chunks, random-access writes and appends are not supported.
- Disable temporary-file and rename workflows, including WinSCP `.filepart`
  uploads. Closing the temporary file triggers ingestion. Overwrite rename is
  not supported, and uploaders cannot read or delete objects.
- Disable post-upload `SETSTAT` operations such as `chmod` and `chmtime` unless
  the server uses `set_stat_option = "ENABLE_NO_OP"`.

If a client disconnects without sending `CLOSE`, Transfer Family commits the
bytes received and logs `PARTIAL_CLOSE`. Agree an integrity check, such as a
checksum or manifest, where the recipient must detect truncated uploads.

## Sender failure notifications

The development configuration uses the `products-poc-slack-test` recipient for
both pickup and failure notices on `products-poc/uploads/`. A route can instead
configure separate sender and pickup channels. A shared channel must be
authorised for both audiences. A failure notice contains an MFT support reference
and a link to `#ask-integration-hub`, not a filename, pickup link or diagnostic.
Only Slack failure notices are implemented.

| Outcome | What triggers the notice |
| --- | --- |
| File quarantined | A confirmed quarantine `FileRouted.v1` event. |
| File routed to investigation or delivery action failed | A `FileManualInterventionRequired.v1` event from the [manual-intervention emitter](manual-intervention/README.md#deployment-order). That component must be deployed. |

**If a notice is missing**, check the most-specific matching route in the live
dispatch configuration. No match or no Slack recipient means no notice. An
empty matching configuration does not fall back to a parent route. An expired
multipart session is not evidence that a delivery failed.

The notifier checks the original `STAGE` receipt against the sender's routing
map in Systems Manager Parameter Store and the matched secret version. If the
file arrived at or before either revision, it suppresses the notice rather than
send information about an earlier upload to a new audience. The map includes
prefixes with no Slack destination: removing one must not send an older
upload's notice to its parent channel. A routing map update affects all
prefixes for that identity. A missing or inconsistent receipt is an
error; do not reconstruct it to force a notification.

The notifier cannot read or copy files. It records completed publishes to
suppress repeats, but an ambiguous SNS response can still result in a duplicate.
SNS acceptance is not proof that Slack displayed a message.

## Operational alerts

The [parent](locals-cloudwatch.tf), [push-to-S3](push-to-s3/locals-cloudwatch.tf),
[hosted pickup](push-to-s3-with-hosted-pickup/locals-cloudwatch.tf),
[SFTP delivery](push-to-sftp/locals-cloudwatch.tf) and
[presigned pickup](pull-from-presigned-url/locals-cloudwatch.tf) components send
CloudWatch alerts to PagerDuty through encrypted SNS topics. These alerts are
for operators, not senders.

- **Production routing policy:** dead-letter backlogs and terminal delivery
  failures go to `#integration-hub-high-priority-alerts`; other delivery alarms
  go to `#integration-hub-low-priority-alerts`.
- **Other environments:** high-priority alarms go to the low-priority channel.
  Low-priority alarms do not notify.

Connected infrastructure alarms notify PagerDuty when they return to OK.
Terminal delivery failure alarms do not: investigate the transfer before
resolving the incident. Both PagerDuty services use the same member escalation
policy; the channel names do not indicate different support hours.

## Recovering a timed-out transfer

Files up to roughly 300–500 GB should copy in one invocation. Larger files can
exceed the 900-second `stage` or `route` Lambda timeout. Files **over 1,000 GiB**
are rejected before copying: the maximum is 1,000 parts of 1 GiB each.

1. Locate the event in the `stage` or `route` dead-letter queue (DLQ). Use the
   CloudWatch logs and DynamoDB workflow item to confirm the timeout and identify
   the object key and `VersionId`.
2. Check for the `MULTIPART_CREATED` checkpoint and its `multipart_upload_id`.
   Verify that the exact source version still exists in `incoming` for `stage`,
   or in `processing` for `route`.
3. If the multipart upload is still available, invoke the corresponding Lambda
   with the **original EventBridge event** from the message body, unchanged.
   Do not send the SQS envelope. These Lambda DLQs do not support SQS redrive
   back to the function. The copy resumes from the remaining parts.
4. If the file exceeds the limit, or the upload or source version has expired,
   ask the sender to split and resend it. Delete the DLQ message only after
   confirming the outcome. Never clear idempotency records or bypass scanning.

Allow about **two hours** to rebuild the service from Terraform and restore
manually set secrets (RTO). The recovery point objective (RPO) is minimal:
senders keep their original until delivery is confirmed. A bucket or regional
failure may require files in transit to be sent again.

For other incidents, follow the [operations guide](https://user-guide.integration-hub.service.justice.gov.uk/file-transfer-service/operations/)
or the [SFTP delivery recovery instructions](push-to-sftp/README.md).

## Deploying Lambda changes

Terraform packages the root Lambda code. On pushes and pull requests the
`integration-hub-file-transfer` workflow includes `root` in its plan/apply
matrix only when a file directly in this directory changes. Changes under
`lambda/` or `schemas/` alone do not trigger it. Update the date below when
changing root Lambda code.

Lambda last changed: 2026-12-21
