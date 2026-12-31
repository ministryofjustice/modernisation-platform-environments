# Pull from presigned URL

The worker retains a clean file for the configured pickup recipient even if no
Slack notice is requested. When Slack is enabled, it then publishes a custom notification to a
recipient-specific encrypted SNS topic. The Modernisation Platform Chatbot module
connects that topic to Slack. No incoming webhook or new Slack app is needed.

The worker checks the pickup recipient and exact clean file version before
copying. It reads the live Slack settings **after** saving the pickup copy.
If that read fails, the file stays available. A queue retry reuses the copy
and its original collection deadline; it does not send to a different channel.

Development targets `#integration-hub-alerts` (`C0CAB9Q6S2U`) in the Justice Digital
workspace (`T02DYEB3A`). The AWS account must first be connected to that workspace
in Amazon Q Developer in chat applications (formerly AWS Chatbot). This is a
one-time account setup; the Terraform module cannot perform the Slack OAuth step.
AWS commands are disabled for this notification integration.

Pickup recipients are configured beside their source prefixes in
`modules/file-dispatch-configuration/locals-<environment>.tf`. The `pickup` block
contains the pickup recipient ID and authorised group IDs. The Slack destination
is under `notifications.on_pickup_ready.slack` and must use the same recipient ID.
Opting into sender failure alerts does not give the sender pickup access or
change where the pickup notice goes. See the [notification settings](../modules/file-dispatch-configuration/README.md#notifications).
Root keeps
the existing Transfer web app identity configuration and application assignments.
This component adds a `READ` grant for each configured group to its recipient's
pickup directory; it does not expand the existing incoming-folder grant.

To retain files without sending pickup messages, keep `pickup` and its groups
and omit `notifications.on_pickup_ready`. The pinned dispatch secret still
identifies the pickup recipient (older versions use its Slack recipient ID).
Change the reviewed notification settings, not the secret. See the
[one-off migration check and deployment order](../modules/file-dispatch-configuration/README.md#enabling-failure-alerts-on-an-existing-route).
Verify with a fresh clean upload: check the pickup copy and its read grant,
and look for a `retained` rather than `published` worker outcome.

For a new deployment, apply the root dispatch configuration before this
component. Root owns the encrypted output topics and the Slack connections.
This component publishes only to its configured pickup topics; it does not
subscribe channels. After applying, upload
a fresh harmless file through the API. Check the retained S3 copy, SNS publication
and the actual Slack message. A `published` worker outcome confirms SNS accepted
it; it does not prove Slack delivery. The message includes the portal link and a
URL-encoded pickup folder/file path, without the S3 scheme or bucket name. Keep the
recipient folder and execution subfolder in the path so users can locate the file
in the portal. The development trial grants the existing `integration-hub` Identity Center group
read-only access to `products-poc-slack-test/` in the pickup bucket. It does not
grant upload/delete access or access to other recipient directories.

The root and this component use separate Terraform states. Root owns the dispatch
secret for `products-poc/uploads/`; this component reads its ARN to configure the
event rule and notifier. Keep the dispatch entry in the shared
`modules/file-dispatch-configuration/locals-development.tf` configuration.

**One-off handover in development and test:** pause uploads and concurrent
applies. Review and apply the updated pickup component first to remove its
old Slack connections, pickup output topics and guardrail. Do not proceed
if the plan proposes deleting retained files, dispatch secrets or access grants.
Then plan and apply the parent to recreate the pickup topics under their existing
names and attach them to the channel connections. Do not run the two applies
in parallel: destroying an old topic after root has adopted its name would
delete the root-managed topic. Notifications are unavailable during the
handover. Confirm a subscribed endpoint on each expected topic and test both
a new clean pickup and a new configured failure before resuming uploads.

Before applying another branch to the same development environment, merge this
configuration into `main` and update that branch from `main`. A branch without the
entry can delete the dispatch secret even while the pickup component remains
deployed. Rebasing the pickup branch alone does not protect against that deletion.

If the secret has been deleted, review and apply a fresh root plan first, then
plan and apply this component. The recreated secret has a new ARN, so the event
rule and notifier configuration must also be updated. Upload a fresh test file
after both applies; recreating the route does not replay earlier uploads.

The former webhook secret is no longer read and Terraform schedules it for deletion
with its 30-day recovery window. It does not need to be populated.

The supported pattern and operations guide are maintained in the
[Integration Hub documentation](https://github.com/ministryofjustice/integration-hub/pull/233).

Run the notifier tests from the repository root:

```sh
PYTHONPATH=terraform/environments/integration-hub-file-transfer/pull-from-presigned-url/lambda/notifier \
  python3.14 -m unittest discover -s terraform/environments/integration-hub-file-transfer/pull-from-presigned-url/lambda/notifier/tests -v
```


## Customer filenames

New pickup copies use the exact clean object's `original-file-name` S3 metadata,
which the upload API supplies and the file mover preserves. For example:
`products-poc-slack-test/<transfer-directory>/monthly-report.csv`.
Slack shows the filename separately as well as the pickup path. Both are URL-encoded
to prevent filenames from introducing Slack mentions or links. The download response
also specifies the filename using UTF-8 Content-Disposition.

The transfer directory continues to isolate uploads with identical filenames.
Path components, control characters and bidirectional formatting characters are removed
from labels; empty/dot-only labels use `download`, and names are limited to S3's key
byte budget. If original-name metadata is absent, the clean object's basename is used.
Existing files are not renamed. Notification retries reuse their saved pickup receipt,
so neither their path nor their collection deadline changes after this deployment.
