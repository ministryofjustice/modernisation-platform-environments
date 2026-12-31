# CP3 token rotation runbook

OP owns the [three CP3 credentials](overview.md#cp3-credentials) on
`mojobservabilityproduction` (`1907875`, `prod-gb-south-1`). Work from
metadata only: never retrieve token values, dump state or enable debug logs.

## Routine renewal

Grafana issues each token for `1440h` (60 days). The provider checks expiry
at **plan time**. The first normal OP production apply planned with less than
`720h` (30 days) remaining replaces each due token and updates its consumer.
`delete_on_destroy = false` leaves previous tokens valid until their original
expiry. A Terraform replacement or the provider's non-deletion warning does
not mean revocation. The overlap is the time left, **not** another 30 days.

Record each expiry and arrange an OP check when its window opens, even
when collection is off. **No apply means no renewal.** If no routine apply
has renewed it, select **observability-platform** in GitHub Actions, then
**Run workflow** on **main**, action **deploy**. Review the fresh plan and
complete the usual approvals. This runs the normal deployment, not just
token rotation; check for unrelated changes. A branch plan does not renew
production. Allow time for verification and the pilot rollout before expiry.

## First cutover

1. Target **10 January 2027**. Confirm actual expiry for all three
   `-bootstrap` tokens in Grafana Cloud. A writer issued around 18 December
   2026 for 30 days expires around **17 January 2027**; use the earliest
   actual deadline, not this estimate. Coordinate the rollout with OCTO.
2. In the Cloud Portal, under **Org Settings** > **Settings**, check
   [Enforce token expiration](https://grafana.com/docs/grafana-cloud/platform/security-and-account-management/security-and-access/authentication-and-permissions/access-policies/#token-expiration).
   If enabled, **Max token expiration days** must permit 60 days. Stop and
   escalate a lower limit or rejected lifetime; do not shorten it silently.
3. Verify the [source inventory and grants](overview.md#before-approving-production-access-changes),
   both editable UIDs, LBAC, proxy URLs and users. Record the writer's
   `AWSCURRENT` version ID and tags in OP production (`eu-west-2`). Resolve
   any unfinished `ALLOY_BOOTSTRAP` stage or concurrent changes first.
4. Complete the [PDC handoff](pdc-token-rotation.md#first-handoff) before
   the combined rollout. For **CP3 only**, expect **4 additions** (three
   rotating tokens and one secret version), **2 in-place** sensitive password
   updates and **no CP3 deletions**. PDC retires its old runtime. Terraform
   forgets three `terraform_data` markers without invoking the helper.
   Stop if a source, policy, grant, KMS key or secret container would change
   unexpectedly. Do not import one-time tokens, remove state manually or
   run the old script. Complete the reviewed OP production apply.
5. [Verify and refresh consumers](#verify-and-refresh-consumers) immediately.
   The old SSM reservations were created outside Terraform. They have no
   effect on rotation. Once cutover is confirmed and the old script is
   retired, OP can remove just these obsolete parameters in `eu-west-2`:

   ```text
   /grafana-cloud/ingest/container-platform-octo-nonlive/bootstrap
   /grafana-cloud/loki/cp3-logs/bootstrap
   /grafana-cloud/prometheus/cp3-metrics/bootstrap
   ```

## Verify and refresh consumers

- Check the new token names, policy IDs, scopes and expiries in Grafana.
  On `cp3-logs` and `cp3-metrics`, verify the same UIDs and
  `secureJsonFields.basicAuthPassword=true`. This flag proves presence,
  not authentication. Confirm the post-apply rules and effective grants
  passed, including pinned app roles. Repeat the [positive and negative
  canary queries](overview.md#pre-collection-access-checks).
- After each writer change, check version IDs and stages on
  `grafana-cloud/ingest/container-platform-octo-nonlive`: the new version
  must be `AWSCURRENT`, the former current version `AWSPREVIOUS`. Confirm
  the `prometheus_user_id` and `logs_user_id` tags have not changed.
- **After each writer change, recreate every running OCTO non-live Alloy
  pod before the previous token expires.**
  The pilot's init container reads the raw token only at pod start. A
  config reload or container restart is not enough. The planned tenant
  module 4.0.0 refresher sidecar is not in this pilot. Roll the active
  `alloy-node`, `alloy-cluster`, `alloy-events` and `alloy-receiver`
  controllers in `grafana-alloy` one at a time. Verify all pods are ready
  and newer than the secret version. Check [ingestion](../../../cloud-platform/README.md#after-activation)
  for fresh logs, metrics and traces, and check for 401/403 errors or drops.

## Failure and rollback

An apply can partially succeed. Pause competing changes. Compare token and
version metadata with a fresh plan; reconcile uncertain writes and orphaned
tokens before retrying. Never revert to the bootstrap script. If permissions
or LBAC are wrong, immediately restrict the affected source and stop
collection; stopping writes alone does not protect historical data.

- **Writer:** if the previous token is still valid and trusted, move
  `AWSCURRENT` back to the recorded version ID in Secrets Manager, then
  recreate pods that picked up the bad version and verify ingestion. This is
  temporary: Terraform does not manage the staging labels. Restore the
  verified new version or arrange a reviewed replacement of the writer and
  repeat the rollout before the old expiry.
- **Readers:** Grafana cannot return the old password. If the update did not
  land, keep the working source and correct the failed apply. Otherwise
  restrict access and use a reviewed Terraform replacement of only the
  affected `grafana_cloud_access_policy_rotating_token.cp3_read["<uid>"]`
  to resend a fresh password in place. Do not recreate the data source.
  Verify authentication and visibility before restoring access.
- **Suspected exposure:** revoke the affected token in Grafana immediately
  under the incident process. Do not rely on expiry or reuse it for rollback.
