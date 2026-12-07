# PDC token rotation handoff

Tracks [ministryofjustice/observability-platform#338](https://github.com/ministryofjustice/observability-platform/issues/338).

## Current safe boundary

All PDC opt-ins use central first issuance and rotator-owned enrolment. **Do not
approve a central development apply until all three old secrets are gone.** Follow the
[one-off cutover](#development-cutover-sprinkler-cooker-and-example): Sprinkler
and Cooker are reissued only with a verified way to restore their agents. Before
revoking Example's tokens, verify rotation is idle and its tenant teardown is complete.

Production is configured with the alpha.6 image (the development digest),
`bootstrap_enabled = true`, `pdc_failure_alerts` for Slack channel `C06RA6C52TW`
and the `cloud-platform` tenant, whose eleven Cloud Platform and Container
Platform accounts all set `pdc_enabled = true`. They use the production Grafana
Cloud stack, not development. The common runtime (Lambda, journal, credential
metadata and monitoring) must be applied **before** these accounts: first
issuance runs in the same apply that creates each account's secret, and needs
the rotator credentials that are uploaded by hand after the runtime exists. Apply
the runtime alone (with `tenant_configuration = {}`, which creates no tenant IAM
grants, secrets, schedules or invocations), then add the accounts, following
[Production rollout](#production-rollout-for-cloud-platform-and-container-platform).
The common runtime has now been applied. The eleven-account onboarding apply
stopped at the managed IAM policy's 6,144-character limit; use the recovery
procedure below, not the initial empty-runtime rollout again.

## Policy budgets and partial-apply recovery

The rotator retains one managed IAM policy, not one policy per account:

- Tenant secret operations match only the current central account/region's
  `grafana-cloud/pdc/????????????-??????` ARN pattern. The twelve question marks
  cover the tenant account ID, and the final six cover Secrets Manager's suffix.
  The secret must also carry `pdc:rotator-stack-id` matching the Grafana stack.
  Terraform adds this authorisation tag only to managed opt-ins when the rotator
  is configured. Retired, unmanaged development secrets do not acquire it.
  The runtime cannot change tags. Enrolment additionally requires
  `pdc:bootstrap=true` and the exact unqualified rotation Lambda ARN.
- Tenant KMS permissions live in each existing tenant key policy: only
  `Decrypt`/`GenerateDataKey`, only the exact central rotator role ARN, through
  regional Secrets Manager, with that tenant secret's exact name and generated
  suffix as encryption context. `Resource = "*"` in a key policy means that
  key only. The wildcard principal is constrained by `aws:PrincipalArn`; this
  grants directly to that role's sessions, without depending on an identity
  policy allow or requiring the role to exist when the policy is saved.
  Explicit denies still apply. No alias-based authorisation is used, avoiding
  [KMS alias/tag ABAC propagation delays](https://docs.aws.amazon.com/kms/latest/developerguide/abac.html).
  Existing tenant-agent grants and key administration are unchanged.
- `AssumeRole` matches only the fixed root-path
  `grafana-pdc-agent-restarter` role, with
  [`aws:ResourceAccount`](https://docs.aws.amazon.com/IAM/latest/UserGuide/reference_policies_condition-keys.html#condition-keys-resourceaccount)
  containing the exact enrolment-eligible account IDs. Only this compact ID list
  grows; there is no arbitrary-account or organisation-wide grant. Tenant role
  trust remains necessary.
- Management and stack-query credentials retain their separate exact secret/key
  ARNs, read/decrypt-only permissions and exact encryption contexts. Their
  `grafana-cloud/pdc-token-rotator/` namespace cannot match the tenant pattern.
- Enrolment has two shared Lambda permissions rather than two per account:
  EventBridge from `rule/pdc-enrol-*`, and Secrets Manager from the tenant
  secret pattern, both restricted to this source account and region. The alert SNS/key policies
  accept only this account/region's `pdc-enrol-*-delivery-failed` alarms and the
  exact function Errors alarm; EventBridge's rotation-failure rule stays exact.
  Empty configurations omit tenant statements and shared enrolment permissions.

`python3 tests/run_pdc_rotation_tests.py` renders the actual Terraform documents
in a disposable root, using synthetic AWS IDs and production's stack ID.
IAM sizes exclude insignificant JSON whitespace; key/topic sizes below count
the emitted bytes. The Lambda figure is an upper bound reconstructed from the
actual permission arguments with maximum-length statement IDs.

| Accounts | Rotator managed policy (limit 6,144) | Alert key (32,768 bytes) | SNS policy (30,720 bytes) | Lambda policy upper bound (20,480 bytes) |
| --- | ---: | ---: | ---: | ---: |
| 0 | 1,473 | 1,282 | 1,065 | 39 (no statements) |
| Current 11 | 2,908 | 1,360 | 1,143 | 1,308 |
| Synthetic 200 | 5,743 | 1,360 | 1,143 | 1,308 |
| Synthetic 211 (200 plus the existing eleven) | 5,908 | 1,360 | 1,143 | 1,308 |

The real module logging inline policy is 324 IAM-counted characters against
the role's 10,240-character aggregate limit; the execution role has one managed
policy attachment against the default ten. Each tenant key policy is 1,432
emitted bytes, independently of the account count. No policy sharding, extra
attachments or inline aggregate workaround is used. The harness also checks
every tenant key/secret policy's size and exercises allowed actions and denied
account, region, namespace, stack, role, encryption-context and bootstrap cases.
These are offline authorisation regression checks, not a live AWS policy
simulation or a functional query-token acceptance test. Re-render before
increasing beyond the tested 211 accounts; the exact-account list is deliberately
bounded by the managed policy quota.

### Recover the failed eleven-account production apply

[Run 46017964671, job 140570747684](https://github.com/ministryofjustice/modernisation-platform-environments/actions/runs/46017964671/job/140570747684)
reported successful creation of all eleven networks, keys, aliases, protected
secrets and secret policies, and tenant data-source resources, before
`CreatePolicyVersion` failed. It reported no completed first-issuance marker.
This is evidence from the apply log, not a substitute for refreshing remote
state or checking version/journal metadata.

1. Reconcile older queued runs and any in-flight rotation first. Review a
   **fresh, full plan with refresh against current state** after this fix; do
   not retry the old saved plan, target resources, remove state, remove
   `prevent_destroy`, clear journals or recreate the issued/protected secrets.
2. Expect in-place rotator IAM, tenant key-policy and secret-tag updates, plus
   the bounded alert policies. Already-created tenant networks, keys, aliases,
   secrets and secret policies must be retained, not replaced. Pending work
   includes eleven first-issuance markers, hourly rules/targets/delivery alarms,
   the bootstrap invoke permission and the two shared enrolment permissions.
   Distinguish unrelated recurring GitHub/X-Ray plugin replacement, Security Hub
   archive `null_resource` replacement and AMG `EDITOR` association drift.
3. **Human approval of the resumed production apply can immediately issue the
   first eleven tokens** as dependencies unblock. Do not approve it merely as
   an IAM-only change. The already-populated protected management/query
   credentials must be preserved; do not upload, rotate or retrieve them for
   this recovery. Credential-version presence and alert-delivery checks were
   reported successful; a functional query-token test was not reported.
4. Let the apply and any invocation settle. Confirm each journal, initial
   `AWSCURRENT` version metadata, enrolment rule/target/permissions and delivery
   alarm before approving tenant agents. If bootstrap fails or issuance is
   ambiguous, follow the [first-issuance reconciliation procedure](#first-issuance-for-a-new-opt-in)
   rather than manually replaying issuance. A fresh plan is required after any failure.

The fix PR stops at human review/apply: it does not merge, approve, apply,
bootstrap, manipulate tokens or resume the held CP3 agents change.

## Development cutover: Sprinkler, Cooker and Example

Book one maintenance window with two separate approvals: the Example tenant
teardown (step 3), then the central development cutover (step 6). Complete
steps 1–5 for **all three accounts** before merging this change or approving
any central development apply. Use metadata only; never retrieve token values.
On 7 December the cleanup operator's scoped AWS SSO access had expired. The
Example plan was cancelled without approval or apply; no live cleanup was
reported. **Hold until scoped access is restored and the checks below are
performed live.** Historical logs and unrefreshed state cannot satisfy them.

| Account | Outcome |
| --- | --- |
| `sprinkler-development`, `cooker-development` | Keep the central networks, keys and aliases. Verify the tenant agents can be restored before replacing the secrets and re-enrolling. |
| `example-development` | Remove the deployed tenant module, then retire its central PDC resources, Grafana Cloud CloudWatch data source and query permissions. Keep the AWS account; do not bootstrap or enrol it again. |
| `cloud-platform-development` and production | No cutover. Do not reset, replace or replay any PDC resource or marker. |

1. **Freeze and identify.** Hold central and tenant applies, including queued
   runs on the old configuration. Verify AWS identity for Observability Platform
   **development**, `eu-west-2`, and the development Grafana stack. For each
   tenant record its account ID, `grafana-cloud/pdc/<account ID>`, current full
   secret ARN, key ARN and Grafana policy ID/region in the
   restricted change record. Protect state backups and plans as credentials.
   In each pilot account, inventory the **live** ECS cluster, service, desired
   and running counts, tasks and active task definition; check its `valueFrom`
   uses the stable partial secret ARN. Verify the execution and restarter roles
   and policies, security group/rules, log group and network. Confirm the network
   is exclusive, neither pilot has a bootstrap marker and the rotator is available.
   The 4 December nuke logs for [Sprinkler](https://github.com/ministryofjustice/modernisation-platform/actions/runs/47425107197/job/145363623843)
   and [Cooker](https://github.com/ministryofjustice/modernisation-platform/actions/runs/47425107197/job/145363623459)
   record PDC resources removed. They do not show what exists today. The services
   were subsequently reported scaled to zero: distinguish an **active service at
   zero** from an absent service. Record the intended positive count from the
   tenant configuration/owner, not the drained count. If inventory cannot be
   verified, stop. **If anything needed to restart is missing, block the cutover
   until there is a reviewed tenant restore plan** that identifies the resources
   and keeps agents down until the new seed is ready.

   For Example, verify its bootstrap marker, the six absences in step 3 and any
   remaining consumers of its private network, CloudWatch data source, roles or
   dedicated key. Stop on an unaccounted consumer. Keep other writers frozen.
2. **Quiesce both paths into Example's rotator before removing roles or tokens.**
   Its agents ran for about 32 hours between the November apply and nuke.
   They could have enrolled: neither agent absence nor an old alert establishes
   the current phase. Disable only `pdc-enrol-example-development`; verify the
   EventBridge rule is `DISABLED` and drain delivered events and queued retries.
   **This does not disable native Secrets Manager rotation.**

   On the exact old ARN, inspect `DescribeSecret` (`RotationEnabled`, Lambda ARN,
   rules, last/next rotation dates) and `ListSecretVersionIds` including deprecated
   versions. Identify the sole `AWSCURRENT` and any `AWSPENDING` version IDs.
   Read both records consistently in `grafana-pdc-token-rotator-state`:
   `rotation_id = SHA-256(full ARN)` for bootstrap/rotation and
   `SHA-256("pdc-enrolment-journal:" + full ARN)` for enrolment. Correlate
   phases and request/version IDs with CloudTrail, Lambda invocations and retries.

   - **Never enrolled:** require a matching `pending` enrolment, completed bootstrap,
     sole current seed, no native schedule or unexplained rotation history and no work in flight.
   - **Enrolled:** require `completed` enrolment, a completed rotation matching
     the current version, and the expected native schedule. `AWSPENDING` on
     that same completed version is valid. Only when idle, cancel the confirmed
     schedule on the full old ARN. Re-read the metadata, stages and both journals;
     verify rotation is off and no invocation or retry raced cancellation.
   - **Stop and reconcile** `enrolling`, `rotation_requested`, failed/unfinished
     rotation or rollback, a separate pending version, missing/mismatched records
     or any other unexplained state (including a schedule configured or cancelled
     outside the journals). Do not proceed on elapsed time or a disabled tick alone.

   Require both triggers inactive and no work in flight before step 3. Leave
   protected secrets and keys intact during tenant retirement. Retain **all
   three accounts'** journals regardless of phase; never clear, copy or TTL them.
3. **Retire only the remaining Example tenant resources.**
   [The 26 November branch apply](https://github.com/ministryofjustice/modernisation-platform-environments/actions/runs/45803057308/job/139851701999)
   created 19 resources under `module.observability_platform_tenant[0]` at
   `03f883d6`. The [27 November Example nuke](https://github.com/ministryofjustice/modernisation-platform/actions/runs/46068230550/job/140738735846)
   removed the ECS service, cluster and task definition, and the security group
   with its two egress rules. The [7 December refreshed plan on `main` at `8a16ed0b`](https://github.com/ministryofjustice/modernisation-platform-environments/actions/runs/47800775787/job/146566397697)
   listed the other **13** for destruction. Its apply was cancelled; the saved
   state still listed 19. Do not use `state rm` to reconcile it.

   | Fresh Example plan gate | Exact scope |
   | --- | --- |
   | **6 already gone; no actions** | Verify the old `grafana-pdc-agent` cluster/service and tasks are absent, the old task definition is not active, and the security group and both `0.0.0.0/0` egress rules (TCP 22 and 443) are gone. Require these six addresses to drop on refresh, with no replacements. An access error is not evidence of absence. |
   | **13 to destroy** | The PDC log group and running-tasks alarm; four roles (`grafana-pdc-agent-execution`, `grafana-pdc-agent-restarter`, `grafana-cloud`, AMG `observability-platform`); the five policy attachments and two inline policies at the exact addresses in the linked plan. |

   After step 2 and live verification, confirm `main` still has no Example tenant
   module. The tenant cleanup owner obtains a **fresh** plan via
   `gh workflow run example.yml --ref main -f action=deploy`. Never use
   `action=destroy` (whole development root) or retry the cancelled apply.
   Dispatch selects `plan_apply` for every configured Example environment.
   Require **0 adds, 0 changes, exactly those 13 destroys** in development, the
   six verified absences, and **no unrelated drift or changes in any environment**.
   Reject even a smaller total or the right total with different addresses.
   Approve only `example-development` via its reviewers; keep writers frozen
   because the apply job re-plans. Require `0 added, 0 changed, 13 destroyed`,
   no tenant module addresses in saved state, and no agent tasks, tunnels or
   running-tasks alarm before revoking anything. Stop on partial teardown.
   Leave AMG's `green-ops` configuration alone: its CloudWatch and Athena
   (`greenops_cur_poc`) entries reference the `observability-platform` role from
   the [decommissioned PoC](https://github.com/ministryofjustice/modernisation-platform-environments/pull/12030).
   Removing the role restores its pre-26 November absence.
4. **Drain the two pilot services, then empty all three Grafana policies.**
   For Sprinkler and Cooker, check version stages, rotator invocations/retries
   and consistent journal reads (`rotation_id = SHA-256(full old ARN)`). Do
   not proceed during rotation/rollback, with a separate pending candidate, or
   with an unexplained missing or failed record. `AWSPENDING` on the completed
   `AWSCURRENT` version alone is normal. With work idle, cancel automatic
   rotation on each **old full ARN** (`aws secretsmanager cancel-rotate-secret --region eu-west-2 --secret-id "$old_arn"`).
   Confirm rotation is disabled and no invocation raced cancellation. Recheck
   the step 1 inventory; keep active services at zero or scale them down,
   and verify no running tasks or tunnels. A missing service is not a drained
   service: require the reviewed restore path before revoking anything.

   Reconfirm Example's rule and native rotation are still off and no invocation
   is in flight. Before deleting any network, inventory all pages of `GET /api/v1/tokens`
   for that exact `region` and `accessPolicyId` with `includeExpired=true`.
   Verify ownership and delete the old token IDs through the approved Grafana
   administration path, including legacy, rotated and expired entries. Re-list
   and require `items: []` with no next page, exactly as the
   [pinned issuer](https://github.com/ministryofjustice/observability-platform-grafana-pdc-token-rotator/blob/v0.1.0-alpha.6/src/pdc_rotator/grafana.py)
   does. Revocation/expiry alone is insufficient if an entry remains listed.
   Stop on ambiguous ownership or non-empty inventory. The [Grafana provider](https://github.com/grafana/terraform-provider-grafana/blob/v3.25.9/internal/resources/cloud/resource_private_data_source_connect_network.go#L211-L220)
   only calls `DeleteAccessPolicy`; do not rely on deleting Example's network to
   revoke any of its tokens. Leave all three networks in place until the apply.
   After revocation, restarting old tasks is not a rollback.
5. **Delete the old secrets, not their keys.** In central development recheck
   each exact full ARN against its recorded name. For Example, force-delete
   its verified ARN with `aws secretsmanager delete-secret --region eu-west-2 --secret-id "$old_arn" --force-delete-without-recovery`.
   For the two test services use the same approved irreversible procedure, or
   wait out the recovery window. Even force deletion is asynchronous: require
   `ResourceNotFoundException` from `DescribeSecret` for **each old ARN and
   each name**, not a deletion date or access error. Keep `prevent_destroy`;
   do not use `-replace`, `state rm`, imports or label edits. Do not run older
   code between cleanup and apply: it would recreate Example's secret but its
   existing marker would not issue a new seed.
6. **Review a fresh, full central plan with refresh from this revision.** If Example's
   old secret still exists, `prevent_destroy` must block the plan; do not bypass
   it. After cleanup, require the following before releasing the single apply:

   | Scope | Expected central plan after cleanup |
   | --- | --- |
   | Example | **No action** for `aws_secretsmanager_secret.gc_pdc_token["example-development"]`; its attached policy is already gone and drops on refresh. Destroy the bootstrap marker, hourly target and rule, delivery alarm, PDC network, KMS alias and dedicated key (scheduled deletion). Destroy the `example-development-cloudwatch` data source and its query permission: the `grafana-cloud` role it assumed was removed in step 3. Remove Example from the shared rotator policy's allowed restarter accounts. |
   | Sprinkler and Cooker | Create the two secrets and policies at their original addresses. The old schedules drop on refresh; remove the two exact-ARN Lambda permissions. Create two bootstrap markers and the hourly rules, targets and alarms. Keep their existing networks, keys and aliases. |
   | Other resources | Keep all shared credentials, invoke permissions and journals. No PDC replacements or marker replays for Cloud Platform development or production. Stop on unexpected changes or a plan from an older head. |

7. **Verify first issuance for Sprinkler and Cooker only.** The apply creates protected
   same-name secrets with **new full ARNs**, installs their policies and invokes
   `bootstrapSecret` once per new marker. Check each new ARN differs from its
   predecessor. Before restarting, `DescribeSecret` must show rotation off and
   no `RotationLambdaARN`, `RotationRules` or `LastRotatedDate`. Require a
   `completed` bootstrap journal and exactly one version across
   `ListSecretVersionIds(IncludeDeprecated=true)`, labelled only `AWSCURRENT`.
   Check each enrolment target names the new ARN.
   If issuance is ambiguous, leave agents down and follow [bootstrap recovery](#first-issuance-for-a-new-opt-in);
   never delete a new secret, token, journal or marker to retry.
8. **Restore Sprinkler and Cooker one at a time.** Recheck the live tenant
   inventory. For an intact `grafana-pdc-agent` service, set its agreed positive
   desired count and force a fresh deployment. If resources are missing, stop:
   use only the separately reviewed tenant restore plan, not a blind ECS restart.
   New tasks fetch the new `AWSCURRENT` at start. Wait for one stable deployment
   and fresh connected-agent samples on the correct `tunnelID`
   matching desired count. The hourly tick then requests native rotation;
   `finishSecret` promotes the rotated token and restarts the agents again.
   Require the rotation and enrolment journals to reach `completed` (tick
   status `enrolled`), the new native schedule to name the rotator and configured
   interval, healthy replacement agents and a working private query where a
   target exists. Check Lambda Errors, `RotationFailed` and each rule's
   `FailedInvocations` alarm. Confirm Example's rule and PDC network are gone,
   its secret name stays absent, and neither its CloudWatch data source nor its
   query permission remains in Grafana Cloud. Do not manually schedule rotation
   or bootstrap again.

## First issuance for a new opt-in

Development enables `bootstrap_enabled` for alpha.6. Its first-issuance accounts
are `sprinkler-development`, `cooker-development` and
`cloud-platform-development`. Only the latter
belongs to the `cloud-platform` tenant in this stack. `cloud-platform-{preproduction,nonlive,live}`
and `container-platform-{octo,laa,hmpps,cd}-{nonlive,live}` use the production stack.
They must not get development agents or development CloudWatch data sources.

Readiness gate for development:

1. Do not apply while any development rotation step is in
   flight, and reconcile (approve or cancel) any older queued development run
   first. Never approve an older apply after a newer one.
2. After the central apply, confirm each new account's bootstrap journal is
   `completed` and `grafana-cloud/pdc/<account ID>` has a single initial version
   labelled only `AWSCURRENT`. Check version metadata only; do not retrieve the
   token.
3. Only then deploy agents, one account at a time. Wait for that account's
   enrolment to reach `enrolled` (its first rotation completed) before deploying
   the next. Prolonged pending enrolment raises the Errors alarm (default one
   day).

1. Use a fresh secret and a network/access policy with **no listed** Grafana
   tokens in that policy/region (including expired tokens). Terraform
   creates only the network, CMK, protected secret and cross-account policies;
   it tags the empty secret `pdc:bootstrap=true` alongside the rotation tags.
   Terraform manages no Grafana token or secret version. Never bootstrap an
   existing secret by clearing its versions or disabling rotation.
2. On creation only, `terraform_data.gc_pdc_bootstrap` invokes the central
   Lambda synchronously: `{"Step":"bootstrapSecret","SecretId":"<full secret ARN>"}`.
   The apply runner needs Python 3, AWS CLI v2 and `lambda:InvokeFunction` on
   that function; the helper uses the runner credentials. Success is HTTP 200,
   no `FunctionError`, JSON `null`. No response, token or request ID is emitted
   or stored in state. The runtime checks all version history, claims issuance
   in its journal and guards the first `AWSCURRENT`; it does not contact ECS or
   query metrics.
3. After confirmed first issuance the team deploys the existing tenant module
   with `grafana_cloud.pdc_agent.enabled = true`; ECS reads the central secret.
   Keep the completed marker at its address. No image, enrolment or destroy
   trigger replays it.
4. After bootstrap, EventBridge invokes the unqualified rotator hourly with
   `{"Step":"enrolRotation","SecretId":"<full secret ARN>"}`. This is a
   readiness check, not a token request. It stays `pending` until one stable
   ECS deployment and a fresh, sustained matching Grafana network count confirm
   that the expected agents are connected. The runtime then requests the first
   rotation and its native 90-day schedule (`rotation_requested`). `enrolled`
   means that first rotation completed, not just that a schedule exists.
   `superseded` means another invocation won the journal update. Further ticks
   do not reset the schedule or reissue the seed.

**If bootstrap fails:** the shared Lambda has one concurrency slot. Another
tenant's rotation can occupy it. The helper retries only a Lambda
Invoke `TooManyRequestsException`, which rejects the request before the handler
runs. It waits 10, 20, 40, then up to fourteen 60-second intervals (15 minutes
10 seconds of backoff in total). Other service errors report only their code
when recognised. A `FunctionError`, read timeout, unrecognised error or invalid
response stops the helper without another attempt. CLI exit 254 alone does
not identify throttling.

An apply that adds several opt-ins at once
starts their bootstrap invocations in parallel, up to Terraform's
default parallelism of 10. They share the single slot with each other, scheduled
rotations and hourly enrolment ticks, so most wait inside the helper's retry
budget. If an invocation runs long, others can exhaust that budget; handle each
failed marker as below.

Before allowing another apply, let any in-flight invocation finish. Check the
rotation journal, Lambda `Throttles` and `ConcurrentExecutions`, and
Invoke data events if recorded. Check the new secret's version IDs and stages
(not values), its bootstrap journal and the Grafana policy's token history. If
issuance is ambiguous, stop and reconcile: never clear the claim, reseed the
secret, manually taint the marker or rerun an old plan. For `AccessDeniedException`,
check the apply runner's invoke permission on the exact function.

A failed create provisioner normally leaves a tainted `terraform_data` marker.
After reconciliation, review a **fresh** plan: replacing that marker invokes
bootstrap again; it must not replace the secret or any issued token. A matching
completed journal and sole initial `AWSCURRENT` are a runtime no-op before
enrolment. After a successful apply, confirm the completed journal,
`AWSCURRENT`, enrolment rule, target, permissions and delivery alarm before
deploying the tenant agents. A retained, successful marker is not replayed by
an ordinary apply; state loss or explicit replacement is not an ordinary apply.

The function's Errors alarm covers enrolment failures. On the first hourly
check that finds the account not ready, alpha.6 records `pending_since`. On a
subsequent check it raises an error if still pending for **at least 86,400
seconds from `pending_since`**, or within 14 days of seed expiry. This is not
a timer from bootstrap. One error in a 60-second period is enough for the
shared `AWS/Lambda` Errors alarm; the precise alert time depends on tick
delivery. See the [pinned enrolment code](https://github.com/ministryofjustice/observability-platform-grafana-pdc-token-rotator/blob/v0.1.0-alpha.6/src/pdc_rotator/enrolment.py#L218-L245).
The per-rule `AWS/Events` `FailedInvocations` alarm covers delivery failures
that never reached Lambda. Both notify the existing encrypted SNS destination.
Check the journal and AWS/Grafana metadata on alerts; never re-bootstrap an
expired seed or retry an ambiguous rotation request manually.

Only the enrolment reconciler configures native schedules. The runtime can call
`RotateSecret` on authorised
tenant secrets with its own unqualified function and assume only the opted-in
tenant restarter roles. Shared enrolment Lambda permissions restrict EventBridge
and Secrets Manager to their respective rule/secret namespaces and source
account/region; the handler continues to validate each secret's metadata.

## Retire the three CP3 accounts from development

`cloud-platform-preproduction`, `cloud-platform-nonlive` and `cloud-platform-live`
have been retired from the development stack. This did not migrate tokens to
production. For each account, Terraform deleted the Grafana PDC network,
CloudWatch data source and permission, enrolment rule, target, two Lambda
permissions, delivery alarm, bootstrap marker, secret policy and KMS alias. It
forgot, but did not destroy, the `grafana-cloud/pdc/<account ID>` secret and its
KMS key. Those six forgets have been applied in development and their `moved`
and `removed` blocks have since been deleted, so both workspaces can configure
these instance keys again. `cloud-platform-development`, Example, Sprinkler and
Cooker were unchanged.

**Grafana tokens:** the [3.25.9 provider](https://github.com/grafana/terraform-provider-grafana/blob/v3.25.9/internal/resources/cloud/resource_private_data_source_connect_network.go#L211-L220)
calls only `DeleteAccessPolicy(region, id)`; it does not delete tokens individually.
The [API reference](https://grafana.com/docs/grafana-cloud/learn-and-build/developer-resources/api-reference/cloud-api/)
documents a successful policy deletion but does not guarantee what happens to
existing tokens on that call. Confirm that the tokens under the three retired
development networks were deleted by their recorded token IDs, and that the
three policy IDs are gone. If either is not the case, reconcile it through the
approved Grafana administration path. Forgetting or deleting an AWS secret does
**not** revoke a Grafana token.

### Manual AWS cleanup after the handoff

The three secrets and KMS keys still exist in **Observability Platform
development**, `eu-west-2`, but are no longer managed by Terraform. Delete them
in a reviewed operator session, one retired account at a time. Do not run these
as Terraform provisioners. Terraform has deleted the KMS aliases, so take
`secret_arn` and `key_arn` from the restricted change record, not from an alias
or a name search. In a shell with tracing disabled, recheck identity, region
and the secret/key pairing:

```bash
set -eu
: "${AWS_PROFILE:?select the Observability Platform development profile}"
: "${OP_DEV_ACCOUNT_ID:?set from the approved inventory}"
: "${account:?set the retired account name}" "${tenant_id:?set its verified AWS account ID}"
: "${secret_arn:?set from the change record}" "${key_arn:?set from the change record}"
case "$account" in
  cloud-platform-preproduction|cloud-platform-nonlive|cloud-platform-live) ;;
  *) exit 1 ;;
esac
export AWS_REGION=eu-west-2 AWS_DEFAULT_REGION=eu-west-2
test "$(aws sts get-caller-identity --query Account --output text)" = "$OP_DEV_ACCOUNT_ID"
test "$(aws secretsmanager describe-secret --secret-id "grafana-cloud/pdc/$tenant_id" --query ARN --output text)" = "$secret_arn"
test "$(aws secretsmanager describe-secret --secret-id "$secret_arn" --query KmsKeyId --output text)" = "$key_arn"
test "$(aws kms describe-key --key-id "$key_arn" --query KeyMetadata.Description --output text)" = "Encrypts the Grafana Cloud PDC agent token for $account"
```

Confirm the Grafana token checks above first. Then schedule the **secret
first**, with a 30-day recovery window:

```bash
set -eu
case "$account" in cloud-platform-preproduction|cloud-platform-nonlive|cloud-platform-live) ;; *) exit 1 ;; esac
test "$(aws sts get-caller-identity --query Account --output text)" = "$OP_DEV_ACCOUNT_ID"
test "$(aws secretsmanager describe-secret --region eu-west-2 --secret-id "grafana-cloud/pdc/$tenant_id" --query ARN --output text)" = "$secret_arn"
test "$(aws secretsmanager describe-secret --region eu-west-2 --secret-id "$secret_arn" --query KmsKeyId --output text)" = "$key_arn"
test "$(aws kms describe-key --region eu-west-2 --key-id "$key_arn" --query KeyMetadata.Description --output text)" = "Encrypts the Grafana Cloud PDC agent token for $account"
aws secretsmanager delete-secret --region eu-west-2 --secret-id "$secret_arn" \
  --recovery-window-in-days 30 --query DeletionDate --output text
```

Keep the key enabled through the entire recovery window. Only after the secret
is actually gone (`describe-secret` on that exact ARN returns
`ResourceNotFoundException`, not access denied or a transport error), recheck
that the dedicated key has no other consumers and match its ARN to the recorded
pair. With separate operator confirmation schedule the key for deletion:

```bash
set -eu
case "$account" in cloud-platform-preproduction|cloud-platform-nonlive|cloud-platform-live) ;; *) exit 1 ;; esac
test "$(aws sts get-caller-identity --query Account --output text)" = "$OP_DEV_ACCOUNT_ID"
test "$(aws kms describe-key --region eu-west-2 --key-id "$key_arn" --query KeyMetadata.Description --output text)" = "Encrypts the Grafana Cloud PDC agent token for $account"
aws kms schedule-key-deletion --region eu-west-2 --key-id "$key_arn" \
  --pending-window-in-days 30 --query DeletionDate --output text
```

Do not use force deletion. Retain the journals and the restricted audit record.

## Rotation contract

`grafana-cloud-pdc-rotation.tf` defines the rotation interval and grace period
together as code locals. Enrolment takes the Secrets Manager schedule from the
interval tag; `local.pdc_token_lifetime_days` derives each new
token's expiry period from the same settings. These are not module inputs or
outputs.

Each central `grafana-cloud/pdc/<account ID>` secret carries these tags. They are
an integration contract for the deployed rotator runtime:

| Tag | Meaning |
| --- | --- |
| `pdc:tenant-account-id` | Tenant AWS account containing the agents |
| `pdc:access-policy-id` | Existing Grafana PDC network/access policy ID |
| `pdc:region` | Grafana Cloud region, not the AWS region |
| `pdc:stack-id` | Grafana Cloud stack ID |
| `pdc:bootstrap` | `true` for every opted-in tenant secret |
| `pdc:rotation-interval-days` | Native schedule requested at enrolment (90 days) |
| `pdc:token-ttl-seconds` | Interval plus grace, converted to seconds; expiry offset from issuance |
| `pdc:ecs-region` | ECS region; current pilot accounts use the central account's region |
| `pdc:ecs-cluster` | `grafana-pdc-agent` |
| `pdc:ecs-service` | `grafana-pdc-agent` |

The Lambda must read and validate these settings rather than hard-code another
cadence. Shortening an interval or changing expiry settings must not change the
expiry of the currently deployed token. If PDC is enabled in a different AWS
region, extend the account configuration and region metadata before onboarding.

The confirmed role contract is
`arn:aws:iam::<observability-account-id>:role/grafana-pdc-token-rotator`, at path
`/`, assuming
`arn:aws:iam::<tenant-account-id>:role/grafana-pdc-agent-restarter`. The runtime
derives the tenant role ARN from the account ID.

## Shared Lambda deployment

The dedicated repository is
`ministryofjustice/observability-platform-grafana-pdc-token-rotator`. The
development image is [v0.1.0-alpha.6](https://github.com/ministryofjustice/observability-platform-grafana-pdc-token-rotator/releases/tag/v0.1.0-alpha.6).
The [publish job](https://github.com/ministryofjustice/observability-platform-grafana-pdc-token-rotator/actions/runs/45822655850/job/139919808939)
verified and signed the single image manifest
`sha256:e5f367b6af986020ff291b095f7ef0a44f56c7c7acd241fbaaae9484c81884c2`.
Development pins this digest, not the tag. Do not use alpha.5 for bootstrap:
it rejected the `AWSCURRENT` label that Secrets Manager automatically adds to a
secret's first version, so it failed after storing the candidate. Alpha.6
resumes from that journalled state. The earlier `v0.1.0-alpha.1` artifact was a
manifest list rejected by Lambda and is not deployable; do not use its digest.

The development environment publishes the repository URI as an SSM `String`
parameter at
`/observability-platform/grafana-pdc-token-rotator/ecr-repository-uri`. It
constructs the URI in `eu-west-2` from the core shared services production
account ID in `environment_management` and the repository name. This parameter
is development-only. The Lambda image URI uses the same derived registry and
repository, followed by `@` and the configured digest. No account ID is hard-coded.

The environment configuration's optional `pdc_failure_alerts` object declares
the Slack destination; in development its `slack_channel_id` is
`C06ALD6LX55`. Terraform creates a KMS-encrypted SNS topic named
`grafana-pdc-rotation-failures-development` and an Amazon Q Developer (AWS
Chatbot) Slack channel configuration subscribed to it. CloudWatch alarm and
EventBridge publish permissions are restricted to their respective alert/rule
ARNs and this AWS account. This is notification-only: the channel configuration
uses the required CloudWatch read-only guardrail and has no managed policies
attached to its channel role. Production uses Slack channel `C06RA6C52TW` and
the topic `grafana-pdc-rotation-failures-production`.

Before applying the development Terraform configuration, complete this
one-time manual prerequisite: authorise the MoJ Slack workspace in **Amazon Q
Developer in chat applications** in the Observability Platform development AWS
account, then run `/invite @Amazon Q` in the Slack channel. The channel
configuration cannot be created until both steps are complete.

Verify delivery after applying by sending a test message from the Amazon Q
Developer console to the configured channel, then publishing a test message to
the SNS topic (its ARN is visible in the SNS console). Confirm both messages
arrive in `#observability-platform-development-alerts`.

The optional `pdc_token_rotator` configuration contains only:

| Field | Required value |
| --- | --- |
| `image_digest` | Released image digest, validated as `sha256:` followed by 64 lowercase hexadecimal characters |
| `bootstrap_enabled` | Required for every PDC opt-in; enables first issuance and hourly enrolment with a compatible pinned image |

Terraform creates `grafana-cloud/pdc-token-rotator/management-token` and
`grafana-cloud/pdc-token-rotator/stack-query-token` in the current environment's
AWS account and region, each with its own rotation-enabled customer-managed key.
The aliases are `alias/grafana-cloud-pdc-token-rotator-management-token` and
`alias/grafana-cloud-pdc-token-rotator-stack-query-token`. These are separate from
the tenant `grafana-cloud/pdc/<account ID>` secrets. No secret-version resource is
created for these credentials. The Lambda may only read the credential values
and decrypt each with its own key through Secrets Manager and that secret's
encryption context.

Terraform also creates the stack-scoped Cloud access policy
`pdc-token-rotator-development`, with exactly `accesspolicies:read` and
`accesspolicies:write`, and the stack service account
`pdc-token-rotator-query-development`. Grafana provider `3.25.9` supports role
`None` and `grafana_data_source_permission_item`: the service account has no
basic-role access and receives only `Query` on `grafanacloud-usage`. The
permission item is non-authoritative and preserves other permissions on that
provisioned data source. The Cloud service-account ID includes the stack slug;
the permission item uses only its numeric service-account portion.
Terraform creates no tokens for either identity.

This deploys the Lambda using the existing module/version, exact execution role
name, scoped IAM permissions, bounded Secrets Manager invocation permissions,
Lambda error alarm and a Secrets Manager `RotationFailed` EventBridge target.
The alarm and EventBridge target use the SNS topic created from
`pdc_failure_alerts`; no SNS ARN needs to be supplied.
Initial reserved concurrency is one to serialise rotation invocations.
The Lambda uses a central DynamoDB table (`ROTATION_STATE_TABLE_NAME`) to resume
interrupted rotations. The journal stores progress and version/deployment
identifiers, not credentials. It has point-in-time recovery and deletion
protection; retain it across runtime changes and review retention before
activation. Do not remove it while any rotation could still be retried.
The SNS topic policy created with `pdc_failure_alerts` permits EventBridge and
CloudWatch delivery from only this account's rotation-failure rule, function
Errors alarm and per-tenant tick delivery alarms.
Confirm the Chatbot subscription and delivery before activation.

Lambda receives only the management and stack query secret ARNs through
`GRAFANA_API_CREDENTIAL_SECRET_ARN` and
`GRAFANA_STACK_QUERY_CREDENTIAL_SECRET_ARN`. Use the
stack URL passed in `GRAFANA_STACK_URL` and confirm before activation that
`GRAFANA_USAGE_DATASOURCE_UID` (`grafanacloud-usage`) resolves to the usage data
source and that the credential can query it. Cadence comes from secret metadata.
The rotator derives the metric's `tunnelID` as `<stack ID>/<access policy ID>`
from the existing tags; no manual mapping is needed. The development pilot's
`testSecret` preflight must find a single fresh series with matching stack,
network, tunnel and region labels. Missing or ambiguous matches fail before
promotion. Confirm scrape and ingestion lag before choosing the runtime's metric
freshness, settling and stability settings.
With no tenants this object does not enable rotation or invoke the Lambda.

## Manual credentials after apply

1. In the Grafana Cloud portal, locate the Terraform-created
   `pdc-token-rotator-development` access policy in the stack's Cloud region
   (`prod-gb-south-1`) and add an **expiring** token. Retain the policy's exact
   scopes and stack realm; do not reuse Terraform's Cloud credential. This token
   is used to list and create PDC tokens through `https://grafana.com/api/v1/tokens`,
   never to delete them.
2. In the development stack's service-account settings, create a token for
   `pdc-token-rotator-query-development`. Do not widen its role or permissions.
   It queries
   `/api/datasources/proxy/uid/grafanacloud-usage/api/v1/query` for
   `grafanacloud_grafana_pdc_connected_agents`.
3. Using authenticated AWS credentials for Observability Platform development,
   put each token into its corresponding secret. Prepare protected local files
   containing **only the token string**, with no JSON, quotes or trailing newline.
   Keep files outside the repository, restrict permissions to the owner, and
   delete them securely after upload. Using files avoids putting literal tokens
   in shell history:

   ```shell
   aws secretsmanager put-secret-value \
     --region eu-west-2 \
     --secret-id grafana-cloud/pdc-token-rotator/management-token \
     --secret-string file:///secure/path/management-token

   aws secretsmanager put-secret-value \
     --region eu-west-2 \
     --secret-id grafana-cloud/pdc-token-rotator/stack-query-token \
     --secret-string file:///secure/path/stack-query-token
   ```

   Each call creates `AWSCURRENT` in its previously empty secret. Do not pass
   these values to Terraform or use a Terraform secret-version data source.

The management token's **own expiry and renewal are manual** for now. Record its
expiry and arrange renewal before it expires; issue its replacement through the
Cloud portal and update the same secret. Renew the query token manually too if
it has an expiry. Neither credential is rotated by the PDC rotator.
Uploading credentials does not invoke the Lambda or enable rotation.

## Production rollout for Cloud Platform and Container Platform

These eleven accounts use the **production** Grafana Cloud stack (`1907875`,
`mojobservabilityproduction`) rather than development:
`cloud-platform-{preproduction,nonlive,live}` and
`container-platform-{octo,laa,hmpps,cd}-{nonlive,live}`. Their tenant modules
(v3.2.0, `enable_amazon_managed_grafana = false`, `grafana_cloud.stack =
"production"`, `pdc_agent.enabled = true`) expect everything in this section
to exist in Observability Platform production first.

Roll it out in **two reviewed applies**. First issuance runs in the same apply
that creates an account's secret, and it needs the rotator's management token.
Terraform only creates the two credential secrets empty, so a single apply
would fail at bootstrap. The first change is the common runtime (the
`production` rotator and alerts, with `tenant_configuration = {}`); the second
adds the `cloud-platform` tenant listing all eleven accounts with
`pdc_enabled = true`. Do not merge or apply the second until step 5 passes.

`contrib/check-pdc-readiness.sh` runs the read-only checks below with the
shell's AWS credentials for Observability Platform production. It reads only
resource metadata (names, states, counts, non-secret tags), never secret values
or the journal, and exits non-zero if any check fails.

1. **Authorise Slack (manual, status unknown).** In the Observability Platform
   production AWS account, authorise the MoJ Slack workspace (`T02DYEB3A`) in
   **Amazon Q Developer in chat applications**, then run `/invite @Amazon Q`
   in channel `C06RA6C52TW`. The channel configuration cannot be created until
   both are done. Check with `bash contrib/check-pdc-readiness.sh slack`: the
   workspace line must `PASS` (the channel line warns until the first apply).
2. **Confirm the external prerequisites (read-only).**
   - Stack: `terraform output grafana_cloud_stack` in production (or the
     Grafana Cloud portal) shows ID `1907875`, which the tenant module hard-codes.
   - Image: the `observability-platform-grafana-pdc-token-rotator` repository
     in core-shared-services-production allows this account to pull, and holds the pinned
     digest. With read access there:
     `aws ecr get-repository-policy --region eu-west-2 --registry-id <core-shared-services-production account ID> --repository-name observability-platform-grafana-pdc-token-rotator --query policyText --output text`
     must list the Observability Platform production account and
     `function:grafana-pdc-token-rotator*`.
   - PrivateLink hub (core-network-services, `10.20.240.0/20`): with its
     credentials,
     `aws ec2 describe-vpc-endpoints --region eu-west-2 --filters Name=service-name,Values=com.amazonaws.vpce.eu-west-2.vpce-svc-0b12fa07b304f0d79,com.amazonaws.vpce.eu-west-2.vpce-svc-04a3bf37de7c4c8be --query 'VpcEndpoints[].[ServiceName,State]' --output text`
     must show both the API and gateway endpoints `available`.
3. **Apply the common runtime.** Review and apply the first change. It creates
   the Lambda (`grafana-pdc-token-rotator`, reserved concurrency 1), the
   `grafana-pdc-token-rotator-state` journal, the two empty credential secrets
   with their keys, the `pdc-token-rotator-production` access policy, the
   `pdc-token-rotator-query-production` service account, the encrypted topic
   `grafana-pdc-rotation-failures-production`, the Amazon Q channel
   configuration, and the Errors alarm and `RotationFailed` rule. It creates
   no tenant resources. Verify with
   `EXPECTED_IMAGE_DIGEST=sha256:e5f367b6af986020ff291b095f7ef0a44f56c7c7acd241fbaaae9484c81884c2 bash contrib/check-pdc-readiness.sh runtime`,
   then send a test message from the Amazon Q Developer console and publish a
   test message to the SNS topic; both must arrive in `C06RA6C52TW`.
4. **Upload both rotator credentials (manual, not created yet).** Follow
   [Manual credentials after apply](#manual-credentials-after-apply) with the
   production names: add an **expiring** token to the
   `pdc-token-rotator-production` access policy (region `prod-gb-south-1`), create a token
   for the production stack's `pdc-token-rotator-query-production` service
   account, and upload each from a protected file with `put-secret-value` to
   `grafana-cloud/pdc-token-rotator/management-token` and
   `grafana-cloud/pdc-token-rotator/stack-query-token` using production
   credentials. Record both expiries and owners for manual renewal. Confirm the
   query token can query `grafanacloud-usage`.
5. **Check the credentials.** `bash contrib/check-pdc-readiness.sh credentials`
   must pass for both secrets.
6. **Apply the accounts.** Review and apply the second change. Per account it
   creates the PDC network `mojobservabilityproduction-<account name>`, a
   rotation-enabled key and `alias/grafana-cloud-pdc-<account name>`, the
   protected secret `grafana-cloud/pdc/<account ID>` (tagged `pdc:bootstrap=true`),
   secret and key policies that trust only
   `arn:aws:iam::<account ID>:role/grafana-pdc-agent-execution`, the one-off
   bootstrap marker, the hourly enrolment rule, target, two Lambda permissions
   and delivery alarm, and a CloudWatch data source that assumes the account's
   `grafana-cloud` role. The rotator policy gains each account's
   `grafana-pdc-agent-restarter` role and secret. Every account bootstraps;
   there is no Terraform token or secret
   version. Expect no other production changes; known plugin and AMG
   `EDITOR` drift is outside this change, so stop on anything else.
   The Lambda has one concurrency slot and the apply starts the bootstraps in
   parallel, so some wait inside the helper's retry budget. If one fails, its
   marker is tainted and the next plan replaces only that marker.
7. **Check first issuance.**
   `bash contrib/check-pdc-readiness.sh accounts` must show every account
   with the production stack ID and a single `AWSCURRENT` version (a completed
   bootstrap journal), all enrolment rules enabled with one target, and no
   delivery alarm in `ALARM`.
8. **Enable the agents in Cloud Platform.** Only then does each account
   enable `pdc_agent.enabled` in its tenant module, one account at a time,
   waiting for its enrolment to reach `enrolled` before the next (the rotator
   has one concurrency slot).

Things to expect:

- Enrolment stays `pending` until an account's agents connect. The Errors alarm
  fires once an account has been pending for 86,400 seconds, or is within 14
  days of its 97-day seed token expiring. Accounts enabled late in a staged
  agent rollout will therefore alert in `C06RA6C52TW` first. To avoid that,
  list only the accounts being enabled in the second change and add the rest
  with their agent changes. Every account must be enrolled within about 83 days of
  its bootstrap.
- The CloudWatch data sources for an account show unhealthy until its tenant
  module creates the `grafana-cloud` role.
- The management and query tokens expire and are renewed manually. The PDC
  rotator does not rotate them.
- Amazon Managed Prometheus data sources for the octo and hmpps accounts are
  not configured here.

## Dependencies before activation

- Confirm the merged tenant-module update in MPE PR
  [#20602](https://github.com/ministryofjustice/modernisation-platform-environments/pull/20602)
  has been deployed before activation. It updates the tenant module pin to a
  release that adds `grafana-pdc-agent-restarter`.
- Confirm the released image can be pulled by Lambda from the cross-account ECR
  repository, including its repository policy. The rotator follows the
  existing Lambda module `7.20.1` deployment pattern.
- Apply the development prerequisites, upload both credentials above, verify the
  scope/realm and the usage query, and agree manual credential renewal ownership.
  The initial runtime contract uses expiry rather than token deletion; do not
  grant deletion scope until its cleanup implementation is reviewed.
- A tenant module release with `grafana-pdc-agent-restarter`, trusted only by the
  agreed central Lambda execution role. The execution role can assume only
  enrolment-eligible accounts' restarter roles, with secret
  read/write/staging and KMS permissions restricted to this environment's PDC
  secrets and keys.
- A proven token acceptance check and a reconnection signal attributable to the
  **replacement** agents. The rotator queries
  `grafanacloud_grafana_pdc_connected_agents` for the network's `tunnelID`.
  Each network must be exclusive to one ECS agent service: the metric counts
  all connected agents on the network and must match that service's desired count.
  Verify that the metric is fresh enough and measures the
  replacement deployment rather than still-connected old agents.
  ECS service stability alone is insufficient: an
  unauthenticated agent can stay running and retrying. Agree any additional log
  or metric permissions before extending the tenant role.
- A bounded restart/verification/rollback sequence within Lambda's 15-minute
  limit, including retry idempotency and concurrent invocation handling.
- A configured `pdc_failure_alerts` destination in the environment. Confirm
  both SNS and Amazon Q delivery before activation.

## Monitor and accept the first rotation

- Follow the Lambda's four Secrets Manager steps: `createSecret` creates an
  expiring Grafana token as `AWSPENDING`; `setSecret` verifies the pending
  version; `testSecret` validates it through PDC signing and confirms the
  connected-agent baseline; `finishSecret` journals and promotes it, forces a
  new ECS deployment, and verifies replacement agents.
- Watch the `grafana-pdc-token-rotator` CloudWatch log group, the rotation
  journal (it stores phases and identifiers, never credentials), the secret's
  `VersionIdsToStages`, the `grafana-pdc-token-rotator-errors` alarm and
  `RotationFailed` EventBridge/SNS delivery to
  `#observability-platform-development-alerts`. Do not log or fetch token
  values.
- Confirm success only when the new version is `AWSCURRENT`, the former current
  version is retained as `AWSPREVIOUS`, the journal reaches `completed`, and
  the new ECS deployment is stable with the expected task definition and
  desired running count. Confirm fresh connected-agent samples for the
  tenant stack/network/region labels match that count after the configured
  settle period and across the stability period. Finally, verify a real
  private-data-source query through the network.

### Failure and rollback

The runtime fails closed before promotion if the pending token, service, or
metric preflight is invalid. If rollout verification fails after promotion, its
durable journal records the recovery phase; the Lambda moves `AWSCURRENT` back
to the recorded previous version, restarts the service on that credential, and
verifies reconnection. Confirm the resulting current version, deployment,
journal, and alarm rather than assuming rollback succeeded.

If the journal shows rollback incomplete or the current version is not the
recorded known-good version, treat this as an incident: prevent another
rotation invocation, retain `AWSPENDING`, `AWSCURRENT`, and `AWSPREVIOUS`, and
use the recorded version IDs to restore the known-good current version and
force an ECS deployment on it under the incident lead's direction. Verify
fresh connected-agent samples and a PDC query before resuming automation.
Never delete a candidate token or manually clear staging labels while an
invocation may still be running. Do not revoke the original token on failure.

Historical Terraform state versions, backups and plans may still contain the
original pilot token values and must follow sensitive-state retention controls.

Production activation is the separate, reviewed two-apply rollout in
[Production rollout](#production-rollout-for-cloud-platform-and-container-platform),
only for the accounts listed there. Review the development evidence for scheduled
rotation, retries, interrupted invocation recovery, rollback, and cleanup
before approving it.

## Focused validation

From the repository root:

```shell
python3 terraform/environments/observability-platform/tests/run_pdc_rotation_tests.py
```

The runner copies the real PDC files and their provider constraints into a
temporary root, initialises without a backend, validates, then runs Terraform
tests with mocked providers. Registry/module downloads require network access;
no AWS or Grafana credentials, live backend or real API calls are used. It checks
per-account metadata, 90-day enrolment intervals, 97-day token lifetime,
bootstrap eligibility for every opt-in, production runtime IAM without tenants, separate credential
keys/secrets, least-privilege Grafana identities, digest validation, scoped
runtime permissions, hourly enrolment payload and separate delivery and runtime
alarms. A stub CLI checks the synchronous
bootstrap request, throttle-only backoff and redaction, and non-replay across
an image change, tick target replacement and teardown. Disposable local-state
tests verify failed marker replacement and no replay after success.
A negative test confirms secret protection rejects destructive
account disablement. These are not live issuance or reconnection tests.
