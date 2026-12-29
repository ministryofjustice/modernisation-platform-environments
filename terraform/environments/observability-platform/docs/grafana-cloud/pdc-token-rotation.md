# PDC token rotation runbook

OP owns one Grafana signing token for each `pdc_enabled` account, in the
corresponding OP stack and AWS account (`eu-west-2`). The tenant owns its
ECS service. Work from metadata only. Never fetch, print or copy tokens,
dump state, enable debug logging or put secrets in a change record.

## Routine renewal

`grafana_cloud_access_policy_rotating_token.gc_pdc` uses the network's raw
`pdc_network_id` (the signing access policy ID), not the composite Terraform
ID. Grafana issues a **60-day** token (`1440h`). A fresh plan with less than
**30 days** (`720h`) left replaces it on the next normal apply. Terraform
does not revoke the old token (`delete_on_destroy = false`). The overlap is
only the time left until its original expiry.

Terraform sends the raw token via `secret_string_wo` to the existing
`grafana-cloud/pdc/<tenant account ID>` secret. Expiry determines the write
revision. AWS promotes the new version to `AWSCURRENT` and moves the previous
current version to `AWSPREVIOUS`. **The Grafana resource stores the token in
OP state.** OP accepts that member-account CI roles may read it. Protect
plans, state history and backups; write-only delivery avoids another copy,
not this exposure.

**No apply means no renewal.** OP must record the actual expiry of every
token, including seeds without agents, and check each stack as its window
opens. If no normal apply has renewed it, run **observability-platform**
in GitHub Actions, **Run workflow**, **main**, **deploy**. Review both
environments and unrelated changes; use the usual approvals. A plan alone
does not rotate. Do not wait for expiry. After every change
[verify each network](#verify-each-network). There is no longer a Lambda
alarm, hourly enrolment check or Secrets Manager timer.

## First handoff

Coordinate one change window with OP and the tenant teams. Do development
(`1907843`) first and verify it before production (`1907875`). Both stacks
use `prod-gb-south-1`. **Plans are intentionally blocked while the old
writer is active.** A PR can apply development after approval. Never
approve an old run, apply a stale plan, target around the guards or let an
old revision restore the Lambda, grants, concurrency or rules.

1. **Check deadlines before freezing anything.** Verify that Grafana Cloud
   **Org Settings > Settings > Enforce token expiration** allows at least
   60 days in each organisation, and the existing Terraform Cloud policy
   can manage tokens on these networks. Stop and escalate a lower limit
   or rejected lifetime. Check the actual expiry of **every** old PDC and
   [CP3 token](cp3-token-rotation.md#first-cutover). Allow time for rollback.
   Target **10 January 2027** for CP3; the pilot writer may expire around
   **17 January 2027**. The earliest confirmed expiry wins. Escalate if
   PDC preparation puts that deadline at risk.
2. **Inventory, don't infer.** In a restricted change record, map each stack,
   tenant, network and policy ID to its secret and CMK ARNs, version IDs,
   stages, token IDs, expiries, native rotation settings and next window.
   Use Grafana token metadata, `DescribeSecret` and `ListSecretVersionIds`
   including deprecated versions. Check for *all* schedules targeting
   `grafana-pdc-token-rotator`, including out-of-inventory secrets. Some
   accounts may be seeds, unenrolled or still on 90-day rather than 30-day
   schedules. Do not re-enrol or migrate schedules to a different cadence.
3. **Check actual consumers.** Confirm the tenant's `grafana-pdc-agent`
   cluster, service, deployment ID, desired count, execution and restarter
   roles and a healthy [baseline](#verify-each-network). Confirm the apply
   runner has Python 3 and AWS CLI v2 and the [role chain](#agent-refresh)
   is permitted, including boundaries and SCPs. The checked-in flags reflect
   tenant configuration, not evidence of deployment. If the service has
   never been installed, review a correction to `pdc_agent_deployed = false`
   before handoff. Do not classify access denied, missing expected roles,
   zero tasks or an unhealthy deployment as an absent pilot.
4. **Stop new work.** Freeze competing OP and tenant changes, including
   pending workflow approvals, manual invocations and bootstrap. Disable
   all `pdc-enrol-*` EventBridge rules and confirm delivery has stopped.
   Choose a gap outside the actual native rotation windows. Let outstanding
   requests and retries finish with the original writer. Check concurrent
   executions, queued events, logs, failed deliveries, ECS deployments and
   the [journal](#reconcile-the-journal). Do not interrupt a promotion.
5. **Freeze the writer.** Set reserved concurrency on the exact legacy
   function to **0**. This does not terminate an invocation in progress.
   Confirm no executions remain, allowing at least its 900-second timeout
   and metric delivery delay. Recheck the journal and stages. For each
   idle, rotation-enabled secret owned by this function only, use
   `CancelRotateSecret` with the verified full ARN. Skip disabled or
   never-enrolled secrets. Cancellation can leave an unfinished request:
   re-read the journal, stages and `RotationEnabled` after propagation.
   Stop on any discrepancy. Do not blindly strip `AWSPENDING`.
6. **Secure recovery.** Verify deletion protection and PITR on the journal;
   preserve required logs and audit evidence before the module's log group
   is deleted. Inventory the two legacy credential containers and their
   exact keys and aliases. Revoke only the dedicated rotator management
   and stack-query tokens in Grafana after reconciliation. Do not revoke
   PDC signing tokens, the OP provider credential or the Terraform Admin
   service account. Remove only `AllowRotatorToDecryptCredential` from
   the two retained credential CMKs in the approved operator session,
   preserving administration, encryption and recovery. Record the owners
   and retention deadlines [below](#retire-recovery-resources).
7. **Attest and re-plan.** Only now tag the unqualified legacy Lambda
   `pdc:handoff=reconciled`. The plan requires that tag and zero reserved
   concurrency while the function exists. It rejects active schedules,
   `PDCBOOTSTRAP`, a separate `AWSPENDING` and missing current versions
   (except an empty container before agent deployment). It checks deployed
   accounts by exact name even if `ListSecrets` lags. These are plan-time
   checks, not a lock or a journal reader. If the function is unexpectedly
   absent, stop and resolve partial removal. Keep the freeze through apply,
   repeat the checks immediately before approval, and invalidate the
   attestation and plan if anything changes.
8. **Review the [plan](#expected-first-plan)** and complete the authorised
   deployment. OP can roll multiple services concurrently. Monitor all
   affected accounts, not just one. Verify development before releasing
   production. After the production writer changes, **recreate all OCTO
   non-live Alloy pods during overlap** and check CP3 readers and ingestion
   as described in the [CP3 runbook](cp3-token-rotation.md#verify-and-refresh-consumers).

### Reconcile the journal

Use consistent reads on `grafana-pdc-token-rotator-state`. In the alpha.6
runtime, `rotation_id` is the lowercase SHA-256 hex digest of the exact UTF-8
secret ARN for issuance/rotation, and of `pdc-enrolment-journal:<ARN>` for
enrolment (no trailing newline). The `state` JSON string must identify the
same ARN and revision as the record. Consult the deployed release for other
versions. Never edit or clear journal records to make the checks pass.

- For a completed bootstrap or rotation, match its `request_token` to the
  sole current version. `AWSPENDING` on that same completed version is not
  a second pending request. Verify the policy, expiry and current consumers.
- A seed may have no enrolment record or be `pending` while awaiting agents.
  Confirm no request was sent, no schedule exists and the seed is the
  completed issuance. An empty secret is only acceptable if there are no
  agents, previous versions, issued tokens or outstanding operations.
- For an enrolled account, match the completed enrolment and latest
  successful rotation. Reconcile `enrolling`, `rotation_requested`,
  unfinished bootstrap/rotation, expired, failed or rolled-back records,
  unexpected versions and ambiguous writes **before** attesting. Use the
  old runtime's recovery procedure under incident control with Terraform
  issuance blocked. If another invocation is needed, explicitly restore
  only the reviewed old path, then repeat the freeze and checks. Never
  initiate a second issuance to discover what the first operation did.

### Expected first plan

| Action | Scope |
| --- | --- |
| Add | One rotating signing token and one secret version per opt-in (3 development, 11 production as configured); one `terraform_data.gc_pdc_refresh` per deployed service. Production CP3 adds three tokens and a version and changes two passwords in place. |
| Update/move | Remove obsolete enrolment tags and per-key rotator access in place. Move the trusted role, managed policy and attachment from the old addresses; narrow the trust and permissions. Do not replace the role. |
| Destroy | Old Lambda and module-only logging resources, invoke grants, enrolment rules, targets and alarms, rotation failure rules, alarms, SNS, alert key and Chatbot resources (including the `random_string` name suffix), development ECR URI parameter, dedicated Grafana management policy, query account and its usage grant. |
| Forget only | Old bootstrap markers, protected journal, two dedicated credential containers, their keys and aliases. No credential or journal deletion. |
| Preserve | PDC networks/signing policies, tenant secret containers, aliases and keys, tenant read grants, ECS and data sources, CP3 access controls and the separate AMG rotator. Stop on unexpected replacement or destruction. |

Keep `hashicorp/random` declared until both stacks have removed the Chatbot
suffix. Do not import bootstrap tokens or run the old scripts. Terraform issues
successors; the old signing tokens stay valid for recovery until expiry.

## Agent refresh

ECS resolves `GCLOUD_PDC_SIGNING_TOKEN` only when a task starts. The first
refresh marker and each new secret version ID run `contrib/refresh-pdc-agents.py`
from Terraform. A no-op does not restart tasks. The helper handles **only**
STS and ECS; the token never enters its arguments, environment or logs.

The apply runner uses the OP `github-actions-apply` role, not the provider's
`MemberInfrastructureAccess` session. It assumes the same-account
`grafana-pdc-token-rotator` role, whose exact ARN the pinned tenant modules
trust. That role now trusts only the apply role and can only assume
`grafana-pdc-agent-restarter` in the configured deployed tenant accounts.
Each tenant grants `ecs:DescribeServices` and `ecs:UpdateService` only for
its own `grafana-pdc-agent` service. No Lambda trust, tenant resource
ownership, Grafana credential or Secrets Manager grant is needed for restart.

The helper requires a stable active service, forces one rolling deployment
and waits up to ten minutes for the **new** primary deployment to complete
at the original desired count. This does not prove Grafana connectivity.

## Verify each network

1. Check token metadata and new expiry on the same signing policy. Confirm
   `AWSCURRENT` is the new version, `AWSPREVIOUS` is the recorded old one
   if present, and native rotation is off. No agents yet: record the
   expiry and outstanding tenant deployment; don't report tunnel health.
2. For deployed services, check that the new primary is complete, old
   tasks have drained, all running tasks started after publication,
   `runningCount == desiredCount`, `pendingCount == 0` and there are no
   signing, secret access or connection errors.
3. Allow two minutes to settle. In `grafanacloud-usage`, run an instant
   query for raw samples, substituting exact IDs:

   ```promql
   grafanacloud_grafana_pdc_connected_agents{stack_id="<stack>",networkID="<policy>",tunnelID="<stack>/<policy>",cluster="prod-gb-south-1"}[240s]
   ```

   Require one matching series for the one service on that network, with
   samples after the rollout matching desired count for at least 60 seconds
   and the latest no older than 180 seconds. Check a real private data
   source query through that network. An AWS API data source is not a PDC
   probe. Missing evidence is not a pass; arrange a tenant canary before
   cutover if needed.

## Failure and rollback

Pause competing applies. A failed apply can already have issued tokens,
promoted versions, removed the old writer or rolled some tenants. Compare
each account's recorded IDs, stages, deployments and expiry to a fresh
plan. Reconcile orphaned or ambiguous writes before retrying. Do not
re-enable the Lambda, use an older branch, or run two writers.

- **Refresh failed:** check ECS events and the exact trust chain. An
  uncertain `UpdateService` result may already be rolling. Wait for a
  stable deployment and verify connectivity before retrying. A failed
  provisioner taints the marker. Normally a fresh apply replaces just
  that marker for the affected account, not the token or version. Review
  other due rotations. If the service cannot stabilise, involve the tenant.
- **Connectivity failed:** there is no automatic rollback. Under incident
  control, if the previous token is valid and trusted, move `AWSCURRENT`
  back with `UpdateSecretVersionStage` using the full ARN, recorded good
  version as `MoveToVersionId` and failed current ID as `RemoveFromVersionId`.
  The tenant must force a new deployment, wait for healthy tasks and
  repeat [verification](#verify-each-network). Preserve both versions.
  A rollback can block the managed version's `AWSCURRENT` postcondition.
  Restore a verified successor and roll again, or arrange a reviewed
  replacement of just `grafana_cloud_access_policy_rotating_token.gc_pdc["<account>"]`
  and its dependent version and marker before the old token expires.
- **Exposure or expired predecessor:** never restore a compromised or
  expired token. Revoke compromised credentials in Grafana and use the
  incident process for reviewed replacement. If the migration is abandoned
  *before* issuance, invalidate the handoff tag and pending plans first;
  restore only the recorded prior configuration, reissuing dedicated
  management credentials if necessary, under separate approval.

## First issuance for a new opt-in

1. Check the stack, account ID, organisation limit and tenant ownership.
   Set `pdc_enabled = true`, leaving `pdc_agent_deployed = false`. Apply
   OP first. Confirm the new network, encrypted raw current version and
   expiry. No tenant restart role or service is needed at this point.
2. Deploy `grafana_cloud.pdc_agent.enabled` in the matching tenant stack.
   Check secret access, restarter trust and a working private query.
3. Promptly set `pdc_agent_deployed = true` in OP and apply. This enables
   the scoped role chain and forces one initial refresh even if the token
   has not changed. Verify the service. Don't leave a running tenant
   untracked: future versions would not reach its existing tasks.

Never use opt-out to recover an unhealthy service. Secret destruction is
blocked by `prevent_destroy`. Offboarding needs a separately reviewed
tenant shutdown, credential revocation and retention plan.

## Retire recovery resources

OP must track the unmanaged `grafana-pdc-token-rotator-state` table and
`grafana-cloud/pdc-token-rotator/{management-token,stack-query-token}`
containers, keys and aliases by their exact recorded ARNs. Retain the
protected journal and PITR through recovery and audit retention. After
acceptance confirm dedicated tokens were revoked and no consumers remain.
With separate approval, schedule the exact credential secrets for deletion
with 30 days' recovery. Keep keys enabled until the secrets are confirmed
gone, then check for other consumers before retiring aliases and scheduling
key deletion with 30 days' notice. Only after backup, retention and recovery
sign-off may an operator disable table deletion protection and retire it.
Never force-delete or use a name prefix as authorisation.

## Retired accounts

Example left development on 7 December 2026; its AWS account was kept.
Do not re-enrol it. `cloud-platform-{preproduction,nonlive,live}` moved
to production. Their retired development networks, data sources, grants
and aliases were removed, but their development secrets and keys were
forgotten, not deleted. Never touch their active production equivalents.

For any outstanding cleanup, use a separately approved session, one
account at a time. Verify the old token IDs were revoked and old policies
are gone. Check the caller is OP **development** in `eu-west-2`, match
the name `grafana-cloud/pdc/<tenant ID>` to the recorded full secret ARN,
its `KmsKeyId` to the recorded key ARN and the key description to
`Encrypts the Grafana Cloud PDC agent token for <account>`. Do not use
alias searches. Schedule only that secret with 30 days' recovery. After
`DescribeSecret` returns `ResourceNotFoundException`, repeat the checks
on identity and key, confirm no other consumers, and separately approve
key deletion with a 30-day window. Retain the audit evidence.
