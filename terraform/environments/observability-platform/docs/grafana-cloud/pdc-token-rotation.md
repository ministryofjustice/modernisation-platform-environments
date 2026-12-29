# PDC token rotation runbook

Operating guide for the Grafana Cloud Private Data Source Connect (PDC) token rotator
([ministryofjustice/observability-platform#338](https://github.com/ministryofjustice/observability-platform/issues/338)).
The Terraform is in `grafana-cloud-pdc-accounts.tf`, `grafana-cloud-pdc-rotation.tf` and
`grafana-cloud-pdc-rotator.tf`.

## How it works

Every account with `pdc_enabled = true` gets a PDC network, a KMS key and a protected
`grafana-cloud/pdc/<account ID>` secret in this account. Terraform never manages a Grafana token,
a secret version or a rotation schedule. Instead, a shared Lambda,
`grafana-pdc-token-rotator`, does the following:

1. **First issuance.** When Terraform creates an account's secret, `terraform_data.gc_pdc_bootstrap`
   invokes the Lambda once to issue the first `AWSCURRENT` token.
2. **Agents.** The tenant team then enables `grafana_cloud.pdc_agent.enabled` in its tenant module.
   ECS reads the token at task start.
3. **Enrolment.** An hourly EventBridge rule, `pdc-enrol-<account>`, checks readiness. Once one stable
   ECS deployment and a fresh, sustained Grafana connected-agent count match, it requests the first
   rotation and a native 30-day Secrets Manager schedule.
4. **Rotation.** Secrets Manager invokes the Lambda for each rotation. It issues an expiring token,
   promotes it, restarts the agents, verifies reconnection and rolls back on failure.

| | Development | Production |
| --- | --- | --- |
| Grafana Cloud stack | `1907843` (`mojobservabilitydevelopment`) | `1907875` (`mojobservabilityproduction`) |
| PDC accounts | `sprinkler-development`, `cooker-development`, `cloud-platform-development` | `cloud-platform-{preproduction,nonlive,live}`, `container-platform-{octo,laa,hmpps,cd}-{nonlive,live}` |
| Alert topic | `grafana-pdc-rotation-failures-development` | `grafana-pdc-rotation-failures-production` |
| Slack channel | `C06ALD6LX55` (`#observability-platform-development-alerts`) | `C06RA6C52TW` |

Production's eleven accounts must never get development agents or development data sources.

### Rotation contract

`grafana-cloud-pdc-rotation.tf` sets the interval (30 days) and grace period (7 days) as locals.
Each tenant secret carries these tags, which the deployed runtime reads and validates rather than
hard-coding a cadence:

| Tag | Meaning |
| --- | --- |
| `pdc:tenant-account-id` | Tenant AWS account that runs the agents |
| `pdc:access-policy-id` | Grafana PDC network/access policy ID |
| `pdc:region` | Grafana Cloud region, not the AWS region |
| `pdc:stack-id` | Grafana Cloud stack ID |
| `pdc:rotator-stack-id` | Authorises the rotator for this stack; added only to managed opt-ins |
| `pdc:bootstrap` | `true` for every opted-in tenant secret |
| `pdc:rotation-interval-days` | Native schedule requested at enrolment (`30`) |
| `pdc:token-ttl-seconds` | `3196800`: 30 days plus 7 days' grace, from issuance |
| `pdc:ecs-region`, `pdc:ecs-cluster`, `pdc:ecs-service` | Agent location; cluster and service are `grafana-pdc-agent` |

Changing the interval or grace period doesn't change the expiry of a token that's already been
issued. To enable PDC in another AWS region, extend the account configuration and region metadata
first.

The role contract is `arn:aws:iam::<observability account ID>:role/grafana-pdc-token-rotator`, at
path `/`. It assumes `arn:aws:iam::<tenant account ID>:role/grafana-pdc-agent-restarter`, which the
tenant module creates; the runtime derives that ARN from the account ID.

### Permissions and policy budget

The rotator keeps one managed IAM policy, not one per account:

- **Tenant secrets** match only `grafana-cloud/pdc/????????????-??????` in this account and region,
  and must carry a `pdc:rotator-stack-id` that matches the stack. The runtime can't change tags.
  Enrolment also requires `pdc:bootstrap=true` and the exact unqualified rotator Lambda ARN.
- **Tenant KMS** access is granted in each tenant key policy, to the exact rotator role through
  regional Secrets Manager with that secret's encryption context. No alias-based authorisation.
- **`AssumeRole`** is granted only on `grafana-pdc-agent-restarter`, limited by `aws:ResourceAccount`
  to the enrolment-eligible account IDs. Only this list grows with the account count.
- **Management and stack-query credentials** have separate exact secret and key ARNs. Their
  `grafana-cloud/pdc-token-rotator/` namespace can't match the tenant pattern.
- **Enrolment** uses two shared Lambda permissions: EventBridge from `rule/pdc-enrol-*`, and Secrets
  Manager from the tenant secret pattern.

| Accounts | Rotator managed policy (limit 6,144) | Alert key (32,768 bytes) | SNS policy (30,720 bytes) | Lambda policy upper bound (20,480 bytes) |
| --- | ---: | ---: | ---: | ---: |
| 0 | 1,473 | 1,282 | 1,065 | 39 |
| 11 (current) | 2,908 | 1,360 | 1,143 | 1,308 |
| 211 (tested maximum) | 5,908 | 1,360 | 1,143 | 1,308 |

Each tenant key policy is 1,432 bytes, whatever the account count. Re-run the
[focused tests](#focused-validation) before going beyond 211 accounts.

## Shared Lambda

- **Image:** [v0.1.0-alpha.6](https://github.com/ministryofjustice/observability-platform-grafana-pdc-token-rotator/releases/tag/v0.1.0-alpha.6),
  pinned by digest
  `sha256:e5f367b6af986020ff291b095f7ef0a44f56c7c7acd241fbaaae9484c81884c2` in both environments.
  It's pulled from the `observability-platform-grafana-pdc-token-rotator` ECR repository in
  core-shared-services-production. Don't use alpha.5, which fails bootstrap on the automatic
  `AWSCURRENT` label, or alpha.1, which isn't deployable.
- **Configuration:** `pdc_token_rotator` in `grafana-cloud-tenant-environment-configurations.tf`
  sets `image_digest` (must be `sha256:` plus 64 lowercase hex characters) and `bootstrap_enabled`,
  which every PDC opt-in requires. Development also publishes the ECR repository URI to SSM at
  `/observability-platform/grafana-pdc-token-rotator/ecr-repository-uri`.
- **Runtime:** reserved concurrency is 1, which serialises every rotation, bootstrap and enrolment.
  The DynamoDB journal `grafana-pdc-token-rotator-state` stores progress and version IDs, never
  credentials. It has deletion protection and point-in-time recovery; don't remove it while any
  rotation could be retried.
- **Credentials:** `grafana-cloud/pdc-token-rotator/management-token` and
  `grafana-cloud/pdc-token-rotator/stack-query-token`, each with its own KMS key. Terraform creates
  them empty, together with the Cloud access policy `pdc-token-rotator-<environment>` (only
  `accesspolicies:read`/`write`) and the stack service account
  `pdc-token-rotator-query-<environment>` (role `None`, `Query` on `grafanacloud-usage` only).
  See [Upload the rotator credentials](#manual-credentials-after-apply).
- **Alerts:** `pdc_failure_alerts` creates a KMS-encrypted SNS topic and an Amazon Q Developer Slack
  channel configuration (notification-only). These are subscribed to:
  - the Lambda Errors alarm,
  - the Secrets Manager `RotationFailed` EventBridge rule, and
  - a `pdc-enrol-<account>-delivery-failed` alarm for each account.

### Slack prerequisite

Once per AWS account, before the first apply:

1. Authorise the MoJ Slack workspace (`T02DYEB3A`) in **Amazon Q Developer in chat applications**.
2. Run `/invite @Amazon Q` in the alert channel.

The channel configuration can't be created until both are done. After the apply, check delivery:
send a test message from the Amazon Q Developer console, then publish a test message to the SNS
topic.

### Manual credentials after apply

Terraform never holds these values. For the environment you're configuring:

1. In the Grafana Cloud portal (region `prod-gb-south-1`), add an **expiring** token to the
   `pdc-token-rotator-<environment>` access policy. Keep its scopes and realm. The rotator uses it to
   list and create PDC tokens, never to delete them.
2. In the stack's service-account settings, create a token for
   `pdc-token-rotator-query-<environment>`. Don't widen its role. It queries
   `grafanacloud_grafana_pdc_connected_agents` through `grafanacloud-usage`.
3. Write each token, and only the token string (no JSON, quotes or trailing newline), to an
   owner-only file outside the repository. Upload them, then delete the files securely:

   ```shell
   aws secretsmanager put-secret-value --region eu-west-2 \
     --secret-id grafana-cloud/pdc-token-rotator/management-token \
     --secret-string file:///secure/path/management-token

   aws secretsmanager put-secret-value --region eu-west-2 \
     --secret-id grafana-cloud/pdc-token-rotator/stack-query-token \
     --secret-string file:///secure/path/stack-query-token
   ```

4. Record both expiries and who owns renewal. **The PDC rotator doesn't renew these credentials.**
   Renew them manually through the portal before they expire, updating the same secrets.

`bash contrib/check-pdc-readiness.sh credentials` checks that each secret has exactly one
`AWSCURRENT` version.

## Onboarding an account

### First issuance for a new opt-in

Readiness gate:

1. Don't apply while a rotation is in flight in that environment. Approve or cancel older queued runs
   first, and never approve an older apply after a newer one.
2. Use a fresh secret, on a network with **no** listed Grafana tokens, including expired ones. Never
   bootstrap an existing secret by clearing its versions or disabling rotation.
3. Add the account with `pdc_enabled = true` and apply. Bootstrap runs only when the secret is
   created. It invokes `{"Step":"bootstrapSecret","SecretId":"<full secret ARN>"}` synchronously,
   with the apply runner's credentials (Python 3, AWS CLI v2 and `lambda:InvokeFunction`). Success
   is HTTP 200 with no `FunctionError` and a `null` response. No token or response is written to
   state.
4. Confirm the bootstrap journal is `completed` and the secret has a single version labelled
   `AWSCURRENT`. Check metadata only; never retrieve the token. In production,
   `bash contrib/check-pdc-readiness.sh accounts` does this, along with the enrolment rule, target
   and delivery alarm.
5. Only then enable the agents, **one account at a time**. Wait for each account's enrolment to
   reach `enrolled` before starting the next.

Enrolment results:

- `pending`: agents aren't connected and stable yet.
- `rotation_requested`: the first rotation and 30-day schedule have been requested.
- `enrolled`: that first rotation has completed.
- `superseded`: another invocation updated the journal first.

To run the readiness check before the next hourly tick, invoke the Lambda with the rule target's
exact payload, `{"Step":"enrolRotation","SecretId":"<full secret ARN>"}`. This isn't a token
request.

### Alerts during onboarding

The Errors alarm fires once an account has been `pending` for **86,400 seconds** since the first
check that found it not ready (`pending_since`). It also fires within **14 days of the seed token
expiring**, which for a new seed is about 23 days after bootstrap. For staged agent rollouts, add
only the accounts you are about to enable, so the others don't alert. The `FailedInvocations`
delivery alarm covers ticks that never reached the Lambda. On any alert, check the journal and the
AWS and Grafana metadata. Never re-bootstrap an expired seed or retry an ambiguous rotation by hand.

### If bootstrap fails

The single concurrency slot is shared with scheduled rotations, enrolment ticks and other
bootstraps; an apply starts up to 10 in parallel.

- **Retries.** The helper retries only a Lambda `TooManyRequestsException`, which is rejected before
  the handler runs. It waits 10, 20 and 40 seconds, then up to fourteen 60-second intervals
  (15 minutes 10 seconds in total).
- **No retry.** A `FunctionError`, read timeout, unrecognised error or invalid response stops the
  helper without another attempt. CLI exit code 254 on its own doesn't mean throttling.
- **`AccessDeniedException`.** Check the apply runner's invoke permission on the exact function.

To recover:

1. Let any in-flight invocation finish. Check the rotation journal, Lambda `Throttles` and
   `ConcurrentExecutions`, the secret's version IDs and stages (not values), its bootstrap journal
   and the Grafana policy's token history.
2. If issuance is ambiguous, stop and reconcile. Never clear the claim, reseed the secret, taint the
   marker by hand or re-run an old saved plan.
3. A failed provisioner leaves a tainted `terraform_data.gc_pdc_bootstrap` marker. Review a **fresh**
   plan: it should replace only that marker, which invokes bootstrap again. It must not replace the
   secret. A completed journal with a sole `AWSCURRENT` makes the replay a no-op.

The same applies to a partially failed multi-account apply. Review a fresh, refreshed plan against
current state, and keep already-created networks, keys, aliases, secrets and policies. Don't target
resources, remove state or `prevent_destroy`, or clear journals. **Approving the resumed apply
can issue first tokens immediately**, so don't treat it as an IAM-only change.

## New environment rollout

Production was rolled out like this, and any new environment should follow the same order. First
issuance needs the rotator's management token, so use **two reviewed applies**:

1. **Slack and prerequisites.** Complete the [Slack prerequisite](#slack-prerequisite)
   (`bash contrib/check-pdc-readiness.sh slack`). Confirm:
   - The ECR repository policy allows this account (`function:grafana-pdc-token-rotator*`) and holds
     the pinned digest.
   - The PDC PrivateLink endpoints in core-network-services are `available`.
2. **Runtime only.** Apply the rotator and alerts with `tenant_configuration = {}`, which creates no
   tenant resources. Verify with
   `EXPECTED_IMAGE_DIGEST=<digest> bash contrib/check-pdc-readiness.sh runtime`, then test alert
   delivery.
3. **Credentials.** [Upload both credentials](#manual-credentials-after-apply), then run
   `bash contrib/check-pdc-readiness.sh credentials`.
4. **Accounts.** Add the accounts and apply. Expect per-account networks, keys, secrets, policies,
   bootstrap markers, enrolment rules, targets, permissions, delivery alarms and CloudWatch data
   sources, plus in-place rotator IAM updates. Stop on anything else.
5. **Agents.** Follow steps 4 and 5 of [First issuance](#first-issuance-for-a-new-opt-in).

`contrib/check-pdc-readiness.sh` reads only metadata, never secret values or the journal. It defaults
to production; set `PDC_ENVIRONMENT`, `SLACK_CHANNEL_ID` and `EXPECTED_STACK_ID` for development.

## Move existing schedules to 30 days

Tokens issued before the 30-day change (#20933) were enrolled with a 90-day native schedule and a
97-day TTL. The alpha.6 rotation handler rejects a 37-day TTL against a 90-day schedule. Terraform
changes only the tags, so move each schedule before its next rotation. Do this separately in each
environment:

1. **Inventory** every bootstrapped secret by full ARN. Require all of the following:
   - `completed` enrolment and rotation journals
   - an `AWSCURRENT` that matches the completed rotation
   - no separate `AWSPENDING`
   - native rotation enabled with this environment's rotator

   Stop on anything missing, pending or ambiguous. Let pending accounts finish enrolment normally,
   and **don't call `RotateSecret` on them**.
2. **One idle, enrolled secret at a time**, call
   [`RotateSecret`](https://docs.aws.amazon.com/secretsmanager/latest/apireference/API_RotateSecret.html)
   with the full `SecretId`, its existing `RotationLambdaARN`,
   `RotationRules={"AutomaticallyAfterDays":30}` and `RotateImmediately=true`. Then
   [verify the rotation](#monitor-and-accept-the-first-rotation) and the 30-day schedule
   (`DescribeSecret`) before moving on. If a secret is already on 30 days, verify it instead of
   rotating again.
3. Confirm the tags read `30` and `3196800`. Never reseed a secret, clear journals, bypass
   `prevent_destroy` or add a Terraform-managed schedule.

## Monitor and accept the first rotation

The Lambda runs the four Secrets Manager steps:

- `createSecret` creates an expiring token as `AWSPENDING`.
- `setSecret` verifies it.
- `testSecret` checks PDC signing and the connected-agent baseline. It needs a single fresh series
  with matching stack, network, tunnel (`<stack ID>/<access policy ID>`) and region labels.
- `finishSecret` journals and promotes the token, forces a new ECS deployment and verifies the
  replacement agents.

Watch these without fetching token values:

- the `grafana-pdc-token-rotator` log group
- the journal
- the secret's `VersionIdsToStages`
- the `grafana-pdc-token-rotator-errors` alarm
- `RotationFailed` delivery to Slack

Accept the rotation only when all of these are true:

- the new version is `AWSCURRENT` and the previous one is `AWSPREVIOUS`
- the journal is `completed`
- the new ECS deployment is stable at the desired count
- fresh connected-agent samples match that count across the stability period
- a real private data source query works through the network

Each network must belong to exactly one ECS agent service, because the metric counts every agent
on the network.

### Failure and rollback

The runtime fails closed before promotion if the pending token, service or metric preflight is
invalid. If verification fails after promotion, the journal records the recovery phase, and the
Lambda does three things:

1. moves `AWSCURRENT` back to the previous version
2. restarts the agents
3. verifies that they reconnect

Confirm the resulting version, deployment, journal and alarm; don't assume the rollback worked.

If rollback is incomplete, or `AWSCURRENT` isn't the recorded known-good version, treat it as an
incident:

1. Prevent further invocations.
2. Keep `AWSPENDING`, `AWSCURRENT` and `AWSPREVIOUS`.
3. Under the incident lead's direction, restore the known-good version from the recorded IDs and
   force an ECS deployment.
4. Verify fresh agent samples and a PDC query before resuming automation.

Never delete a candidate token or clear staging labels while an invocation may be running, and don't
revoke the original token on failure.

Historical state versions, backups and plans may still contain pilot token values. Handle them under
the sensitive-state retention controls.

## Retired accounts

- **Example** (development) was removed from Grafana Cloud on 7 December 2026. Its AWS account
  was kept; don't bootstrap or enrol it again.
- **`cloud-platform-{preproduction,nonlive,live}`** were retired from the development stack. They're
  now in production. Terraform deleted their development networks, data sources, enrolment resources,
  markers, secret policies and KMS aliases, but only stopped managing their
  `grafana-cloud/pdc/<account ID>` secrets and KMS keys, which still exist.

Deleting or forgetting an AWS secret **doesn't revoke a Grafana token**. If the retired development
secrets and keys haven't been cleaned up yet, handle them in a reviewed operator session, one
account at a time:

1. Confirm the tokens under the three retired development networks were deleted (by their recorded
   token IDs) and that the three access policies are gone. If not, reconcile them through Grafana
   administration.
2. In the Observability Platform **development** account, `eu-west-2`, with shell tracing off, take
   `secret_arn` and `key_arn` from the restricted change record. Don't use alias or name searches.
   Run the checks, then schedule the **secret** for deletion:

   ```bash
   set -eu
   : "${OP_DEV_ACCOUNT_ID:?}" "${account:?}" "${tenant_id:?}" "${secret_arn:?}" "${key_arn:?}"
   case "$account" in cloud-platform-preproduction|cloud-platform-nonlive|cloud-platform-live) ;; *) exit 1 ;; esac
   export AWS_REGION=eu-west-2 AWS_DEFAULT_REGION=eu-west-2
   test "$(aws sts get-caller-identity --query Account --output text)" = "$OP_DEV_ACCOUNT_ID"
   test "$(aws secretsmanager describe-secret --secret-id "grafana-cloud/pdc/$tenant_id" --query ARN --output text)" = "$secret_arn"
   test "$(aws secretsmanager describe-secret --secret-id "$secret_arn" --query KmsKeyId --output text)" = "$key_arn"
   test "$(aws kms describe-key --key-id "$key_arn" --query KeyMetadata.Description --output text)" = "Encrypts the Grafana Cloud PDC agent token for $account"
   aws secretsmanager delete-secret --secret-id "$secret_arn" --recovery-window-in-days 30 --query DeletionDate --output text
   ```

3. Keep the key enabled for the whole recovery window. Only once `describe-secret` on that ARN
   returns `ResourceNotFoundException`, and the key has no other consumers, do the following with
   separate confirmation:
   1. Re-run the identity and key-description checks.
   2. Run
      `aws kms schedule-key-deletion --key-id "$key_arn" --pending-window-in-days 30`.

   Never force-delete. Keep the journals and the audit record.

## Focused validation

From the repository root (also run in CI by `.github/workflows/observability-platform.yml`):

```shell
python3 terraform/environments/observability-platform/tests/run_pdc_rotation_tests.py
```

The runner copies the real PDC files into a temporary root, then validates them and runs Terraform
tests with mocked providers and a stub AWS CLI. It needs registry access, but no AWS or Grafana
credentials, backend or real API calls. It covers:

- tags, the 30-day interval and the 37-day lifetime
- bootstrap eligibility, and that bootstrap isn't replayed
- throttle-only backoff and redaction
- runtime IAM, both with and without tenants
- scoped Lambda, KMS and SNS permissions, and the policy sizes above
- digest validation
- the enrolment payload and alarms
- protection against destructive account disablement

These are offline checks, not live issuance or reconnection tests.
