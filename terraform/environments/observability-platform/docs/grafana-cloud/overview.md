# Grafana Cloud

`grafana-cloud-stack.tf` creates a new Grafana Cloud stack alongside the existing
Amazon Managed Grafana platform. It does not import or modify the `mojdigital`
test stack or migrate dashboards. Tenants and their AWS accounts, described
below, drive the PDC networks and tokens in `grafana-cloud-pdc-accounts.tf` and
the AWS data sources in `grafana-cloud-data-sources.tf`.

| Terraform workspace | AWS account | Grafana Cloud stack |
| --- | --- | --- |
| `observability-platform-development` | observability-platform-development | `mojobservabilitydevelopment` |
| `observability-platform-production` | observability-platform-production | `mojobservabilityproduction` |

Both stacks use Grafana region `prod-gb-south-1`, hosted on AWS London
(`eu-west-2`). Grafana region slugs are not AWS region names.
Stack names must be globally available.

## Credentials

Create a Grafana Cloud access policy token in the intended Grafana Cloud
organisation with `stacks:read`, `stacks:write`, and `stacks:delete` scopes,
plus `stack-plugins:read`/`write`, `stack-service-accounts:read`/`write` and
`accesspolicies:read`/`write`/`delete` (PDC networks and their tokens are access
policies). Create the policy in the `prod-gb-south-1` region.
Its realm must permit organisation-level stack creation, rather than only
access to an existing stack. The organisation associated with this token
determines where the new stacks are created; the AWS account does not.

Terraform creates the empty secret `grafana-cloud/terraform-access-policy-token`
(`secrets-manager.tf`) in each account and reads it in `data.tf`. Populate its value
manually, as with the other Grafana secrets: the raw token as the secret
string, not a JSON object. Use separate tokens for development and production,
set an expiry, and rotate before expiry. The
`grafana-cloud/admin-user-details` secret holds the admin username and
password as a JSON object (`{"username": "...", "password": "..."}`). It is
unrelated and is not read by Terraform.

Secret values read by Terraform are stored in state and may be present in
saved plans: restrict access to both and to the state backend.

## First deployment order

The data lookup fails if the secret has no value, so deploy in stages:

1. Apply the `secrets-manager.tf` resource only, creating the empty secret in both accounts.
2. Populate the token value in each account.
3. Apply the `data.tf` lookup, provider alias, and `grafana-cloud-stack.tf` stack.

Alternatively, create and populate the secret manually first, then
`terraform import` the `aws_secretsmanager_secret` resource.

## Deployment and existing resources

Folder-scoped dashboard Git Sync, with Grafana edits saved as GitHub PRs, is created automatically once its
GitHub App secrets are populated. See [Git Sync setup and prerequisites](git-sync.md)
for the rollout order, repository layout and credential handling.

The existing `.github/workflows/observability-platform.yml` workflow covers
these files and selects the corresponding account and Terraform workspace.
No new workflow or backend is needed. Review plans for both environments
before applying; the new resources must not replace existing Amazon Managed
Grafana resources.

The default `grafana` provider still targets Amazon Managed Grafana.
Cloud account resources, such as the stack, plugins and PDC networks, explicitly
use `provider = grafana.cloud`. Resources inside the stack, such as SSO, teams,
folders and data sources, use `provider = grafana.stack`, authenticated with the
stack's Terraform service account. Do not repoint the default provider or
existing resources.

Stack destruction and replacement are blocked by `prevent_destroy`, including
the existing workflow's development destroy action. Any intentional stack
deletion requires an explicitly reviewed change to this protection.

## OCTO Alloy first issuance

Apply OP production (`mojobservabilityproduction`, stack `1907875`) with
both [CP3 switches](../../../cloud-platform/README.md#octo-non-live-grafana-alloy-pilot)
**off**. This changes production Grafana permissions even while collection
is disabled. Complete the [source review](#before-approving-production-access-changes)
before approval. No CP3 bootstrap runs in development.

| Credential | Scope and delivery | Create-only SSM reservation in `eu-west-2` |
| --- | --- | --- |
| `container-platform-octo-nonlive-alloy-bootstrap` | `metrics:write`, `logs:write`, `traces:write` for this stack. Adding a scope updates the policy in place; the existing token follows it. After KMS and secret permissions, the writer goes via stdin to Secrets Manager as the raw `SecretString` of `grafana-cloud/ingest/container-platform-octo-nonlive`. Only the OCTO non-live Alloy role gets cross-account access. | `/grafana-cloud/ingest/container-platform-octo-nonlive/bootstrap` |
| `mojobservabilityproduction-cp3-logs-bootstrap` | `logs:read` only on `cp3-logs` | `/grafana-cloud/loki/cp3-logs/bootstrap` |
| `mojobservabilityproduction-cp3-metrics-bootstrap` | `metrics:read` only on `cp3-metrics` | `/grafana-cloud/prometheus/cp3-metrics/bootstrap` |
| `mojobservabilityproduction-cp3-traces-bootstrap` | `traces:read` only on `cp3-traces` | `/grafana-cloud/tempo/cp3-traces/bootstrap` |

The readers have **no** Cloud access policy label filters (they override
team LBAC). Separate tokens limit exposure to one signal and allow independent
recovery and renewal. Only after each source's permissions and rules pass
read-back does the helper set each basic auth password by version-checked
HTTPS PUT. Neither source needs a manually copied first credential.

The four creation-only `terraform_data` provisioners run
`contrib/bootstrap-cp3-grafana.py` independently. From `github-actions-apply`
each assumes `MemberInfrastructureAccess` with a restricted 15-minute session,
reads the existing `grafana-cloud/terraform-access-policy-token` and uses
the relevant policy's API ID. A non-secret request UUID is reserved before
one Grafana token POST. Keep the reservations across applies and rotations.
The helper never retries an ambiguous request or prints response bodies.
No newly issued token enters Terraform, command arguments, Git or Helm.

The **existing** stack service-account key still authenticates the provider
and is also used in sensitive HTTP request headers. Sensitive redacts display;
it does **not** exclude values from Terraform state or saved plans. Protect
both. For each reader bootstrap the key is passed only through the provisioner's
environment, removed before any subprocess and used in memory against
`mojobservabilityproduction.grafana.net` without following redirects. No new
Admin credential is created.

### Verification and recovery

Successful provisioner output may be suppressed. Do not print credentials or
enable verbose traces. Check **metadata only**: Secrets Manager must show
`AWSCURRENT`, no `ALLOY_BOOTSTRAP` stage, and the `prometheus_user_id` and
`logs_user_id` tags. On production Grafana, `GET /api/datasources/uid/<uid>`
must show `secureJsonFields.basicAuthPassword=true` for `cp3-logs`,
`cp3-metrics` and `cp3-traces`. Existing current or
connected targets are not overwritten. A true flag does not prove working
authentication. A later Terraform source update that disconnects the reader
fails its metadata check rather than reissuing.

On failure **leave both switches off**. The helper's error, not a response
body, identifies the recovery path:

- `unsafe source metadata`, `unexpected secure fields`, a missing rule or
  `Unexpected access`: verify the source UID, URL, proxy/basic auth,
  editability, team sync and effective grants. Resolve inherited or custom
  roles separately; do not bypass the checks.
- `put-parameter failed`, `Uncertain Grafana POST/PUT`, an unexpected
  response, HTTP 403/409, unfinished staging or a failed secret write: stop.
  Check the reservation UUID, token names, policy IDs and expiry in Grafana,
  then compare secret version IDs and stages or the source version and
  password flag. Resolve permissions or concurrent edits and reconcile any
  staged version. Never overwrite a competing credential or retry blindly.
- `reader is disconnected`: restrict the source and reconcile the existing
  token and source update. A lost PUT may already have connected the source.
  Verify actual access before restoring use. Revoke orphaned tokens. Only
  after OP confirms no outstanding request, usable bootstrap token or
  populated target remains may it remove the affected reservation and retry
  failed first issuance with a fresh plan. Never delete a successful claim
  for renewal.

**Rotation is separate follow-up work.** Neither ongoing reader rotation nor
Lambda rotation for ingestion is enabled. The PDC rotator manages neither.
All four tokens expire 30 days after issue even if activation is delayed. OP must
renew before expiry on the same policies with distinct names. Securely
update the writer's raw secret and restart Alloy if enabled; update the
readers' secure passwords outside Terraform state. Verify writes and repeat
the access checks before revoking the previous tokens. Do not replay bootstrap.

### Before approving production access changes

**Required before approval and apply:** compare the production plan with
the live data source inventory. Record every Loki, Tempo and core `prometheus`
UID, backend, tenant, existing grants and consumers, not credentials.
The repository is not a complete inventory of hosted resources.

| Source | Treatment and dependency |
| --- | --- |
| Cloud-provisioned Loki and any other Loki UID except `cp3-logs` | Admin-only for users. Existing non-Admin users lose access to these UIDs. |
| Cloud-provisioned traces and any other Tempo UID except `cp3-traces` | Admin-only for users: CP3 traces share the stack's Tempo tenant. Existing non-Admin users lose access to these UIDs. The plan fails if no read-only Cloud traces source exists. |
| `grafanacloud-prom` and any customer Mimir aliases except `cp3-metrics` | Admin-only for users. The authenticated `prometheus_user_id` identifies customer sources regardless of URL. The read-only default uses a London internal NLB rather than the public `prometheus_remote_endpoint`. Record URLs as evidence, not as customer identity. Plan addresses enumerate protected UIDs. |
| `grafanacloud-usage` | Separate Cloud usage metrics. The [PDC rotator](pdc-token-rotation.md#manual-credentials-after-apply) needs its existing Query grant for `grafanacloud_grafana_pdc_connected_agents`. Do not manage its permissions here. Require the read-only Cloud UID and name, Grafana Cloud HTTPS endpoint, basic auth and a distinct numeric tenant. |
| `grafanacloud-ml-metrics` | The editable (`readOnly=false`) forecasting proxy uses the regional `/machine-learning/predict` endpoint and stack ID, not the customer Mimir tenant. Preserve grants only for the verified UID, name, flag, proxy, endpoint and identity. A confirmed customer alias is restricted even with this UID. |
| `<account>-amp` and Amazon Managed Grafana | The `grafana-amazonprometheus-datasource` plugin uses AWS workspaces, not customer Mimir. AMG dashboards are on a separate stack. Both are unchanged. |

`Unclassified Prometheus source` blocks the plan. Verify identities using
the source details, not a name alone. A missing, ambiguous or differently
formatted usage tenant, a repointed PDC source or an unknown non-customer backend
requires review, not a blanket exception. Confirm the PDC service account
can still query usage and that the usage source cannot return CP3 canaries.

**Grafana-managed apps bypass team LBAC.** Ten app service accounts have
fixed roles that can query CP3 and Admin-only sources without team filtering.
They appear on every source, including `cp3-traces` and the Cloud traces
source. Before apply, the `gc_cp3_traces_apps` check warns in the plan if the
Cloud traces source shows any app grant other than the pinned set, naming the
roles; after apply, the access check enforces the pinned set on every Tempo
source as on Loki and Mimir.
ML has Edit access and Assistant can change data source permissions.
Before collection, OP must review any use of CP3 data by ML, SLO, Asserts,
Assistant/LLM, IRM or other apps. Terraform checks each app's role, login,
permission and actions. A new, changed or duplicate app grant stops the
apply until reviewed.

**No forecast or outlier jobs over CP3 metrics without OP review.**
[Grafana forecasts](https://grafana.com/docs/grafana-cloud/ai-tools/machine-learning/forecasting/query-and-alerting/)
can copy observed values into `<forecast_metric_name>:actual` outside the
Mimir LBAC boundary. Check forecast inputs and output names, including
renamed or aggregated series. Confirm `grafanacloud-ml-metrics` contains
no CP3-derived data before collection and repeat on any ML job or proxy change.

Inspect Git Sync's `observability-platform-dashboards` production folder,
hosted dashboards (including default data source references), alert and
recording rules, execution identities, Usage Insights and Grafana Cloud
apps. Non-Admin panels and apps pinned to a restricted UID may fail;
rule evaluation can fail if the evaluator loses Query. Agree migrations
to the appropriate restricted source and check alert behaviour before
removing grants. Do not assume synchronised dashboards or hosted apps
automatically switch UIDs. Resolve all unknown consumers before approval.

### Production Loki, Mimir and Tempo visibility

This is Grafana visibility, not Kubernetes access or a rollout to other
clusters. Production GitHub SSO admits `cloud-platform-engineers` and
`test-webops` with **None** instead of the Viewer fallback and grants Explorer.
Neither gets new AWS or GitHub data source permissions. OP Admin takes
precedence. Existing `cloud-platform` SSO and query grants are unchanged.
No pilot grant goes to `cloud-platform`, `container-platform-aws` or
`container-platform` by virtue of membership.

Terraform removes default Viewer, Editor, team and individual grants from
**every other Loki, Tempo and customer Mimir source**, including Cloud-provisioned
sources, which remain unrestricted Admin fallbacks. The inventory must include
the read-only Cloud sources and separate usage tenant and be below the API's
5,000-result default limit. Reconcile and recheck on inventory changes;
this is not continuous enforcement. An unexpected effective grant fails
the access check; a failed apply does not roll back permissions automatically.

The dedicated `cp3-logs`, `cp3-metrics` and `cp3-traces` sources start without passwords.
Their only explicit
Query grants are the two non-Admin reader teams, **after** checking the exact
LBAC rules: a user with Query but no matching team rule could read everything.
Grafana unions the rules of a user's teams, even for Admins. The synced OP
team has `{ cluster=~".+" }` for collector logs and `{ __name__=~".+" }` for
all named metrics even when an Admin is also an engineer. Use the Admin-only
fallback for logs without `cluster`. Both non-Admin teams use the same rule on
`cp3-logs` and `cp3-metrics`, and both require `is_alloy="false"`:

| Team | Rule |
| --- | --- |
| `cloud-platform-engineers` | `{ cluster=~"<12 CP clusters>",namespace!="grafana-alloy",is_alloy="false" }` |
| `test-webops` | `{ cluster="container-platform-octo-nonlive",namespace="jake-hello-world-dev",is_alloy="false" }` |

Alloy stamps `cluster` and `is_alloy` on every log line and metric in its final
stage and removes supplied copies, so the marker is what admits namespace-less
node, kubelet, cluster-scoped KSM and event data to engineers, as well as API
server (`namespace="default"`) and Envoy Gateway (`envoy-gateway-system`) data.
`test-webops` sees only its namespace: its containers' cAdvisor and probe
metrics, PVC volume stats, KSM, events, application metrics and OTLP data its
pods push. It does not see Envoy metrics for its routes. Metrics
collected before the marker was introduced lack `is_alloy` and are visible to
OP only. The OP and CP roots apply independently: if these rules apply before
Alloy stamps the marker, non-OP access fails closed until it does.
Only trusted collectors should be able to write these labels.

`cp3-traces` (Tempo, `traces_url` + `/tempo`, the stack's traces user ID) uses
[traces LBAC](https://grafana.com/docs/grafana/latest/administration/data-source-management/teamlbac/configure-teamlbac-for-tempo/),
which is **public preview** for Grafana Cloud Traces. Its rules may use only
resource attributes, at most two conditions per rule, and should avoid
negation, which in TraceQL also excludes spans without the attribute. Alloy
sets `cluster`, `namespace`, `pod` and `is_alloy` as resource attributes on
every span, from the sending pod's connection:

| Team | `cp3-traces` rule |
| --- | --- |
| `observability-platform` | `{ resource.cluster=~".+" }` |
| `cloud-platform-engineers` | `{ resource.cluster=~"<12 CP clusters>",resource.is_alloy="false" }` |
| `test-webops` | `{ resource.cluster="container-platform-octo-nonlive",resource.namespace="jake-hello-world-dev" }` |

Because Alloy marks every span from `grafana-alloy` `is_alloy="true"`, these
admit exactly what the logs and metrics rules admit for Alloy's traces. They
differ only for spans Alloy never writes: the engineers' rule does not
separately exclude `grafana-alloy` marked false, and the application rule does
not require the marker. Trace-by-ID lookups keep non-matching spans in a trace
with their attributes redacted (Grafana's default mode).

Grafana enforces traces LBAC only when the stack has the
`teamHttpHeadersTempo` feature toggle (experimental in Grafana OSS). Terraform
reads `/api/frontend/settings` at plan time and grants the reader teams Query
on `cp3-traces` only if it reports the toggle; otherwise the source stays
Admin-only and the `gc_cp3_traces_lbac` check warns in the plan. The traces
canary checks below must still prove enforcement before any application sends
traces.

[Grafana Cloud team LBAC](https://grafana.com/docs/grafana/latest/administration/data-source-management/teamlbac/)
is generally available for Loki and [Prometheus on Mimir](https://grafana.com/docs/grafana/latest/administration/data-source-management/teamlbac/configure-teamlbac-for-prometheus/)
with basic auth, no feature toggle and no cross-tenant querying. Grafana
documents manually created sources, not provisioned ones, and supports
Terraform rules from Grafana 11.5. This design relies on editable API-created
sources with `grafana_data_source_config_lbac_rules`. Verify stack entitlement,
API compatibility and restrictions on read-only sources in production.

### Pre-collection access checks

**Mandatory, pending an authorised production apply.** Keep Alloy off.
OP must verify every Loki, Tempo and Prometheus UID, permissions, team
membership, all three sets of rules and all four credential metadata checks
above. Include
default and newly added sources; resolve any unexpected direct, inherited
or wildcard grants. Check for non-Admin access beyond the two reader teams
and reviewed Grafana app accounts.

1. Using an OP-controlled, approved test sender and write path, publish only
   non-sensitive canary lines and synthetic metric samples, never pod data.
   Use a short recorded time window, `service_name="op-access-canary"` for
   logs and a unique `canary_run` label for metrics. Do not retrieve or
   share the pilot credentials.
   For each of the 12 configured Cloud Platform and Container Platform cluster
   names, send `namespace` examples `jake-hello-world-dev`,
   `jake-hello-world-staging`, `kube-system`, `monitoring` (`is_alloy="false"`)
   and `grafana-alloy` (`is_alloy="true"`), on both logs and metrics.
   Include a missing marker, an unrelated cluster and `grafana-alloy`
   incorrectly marked false. For metrics include synthetic pod readiness
   for those namespaces, and namespace-less node, API server and PV samples
   with `is_alloy="false"` and no tenant labels. Include namespace-less
   samples missing the marker and an unrelated cluster as negative controls.
   Use test-only object names and agree a window that avoids affecting alerts.
   For traces, send canary spans whose resource attributes repeat those cases,
   including a span without `is_alloy`, with a unique `resource.canary_run`.
2. Establish the full positive set as OP first. With fresh sign-ins and
   independently verified memberships, use Explore on `cp3-logs` with
   `{service_name="op-access-canary"} |= "<run-id>"` and `cp3-metrics` with
   `{canary_run="<run-id>"}`, and `cp3-traces` with
   `{ resource.canary_run="<run-id>" }`, plus narrower queries for each denied
   namespace. Check **every** other Loki, Tempo and Prometheus UID as well, including absence
   of CP3 canaries and derived series on the usage and ML sources, not
   just whether the source is listed. A failed write or an empty time range
   is not proof of denial.

| Test identity | Expected on `cp3-logs`, `cp3-metrics` and `cp3-traces` | All other Loki, Tempo and customer Mimir sources |
| --- | --- | --- |
| `test-webops` only | Only `jake-hello-world-dev` on `container-platform-octo-nonlive` marked `is_alloy="false"`; no staging, system, monitoring, Alloy, namespace-less node, API server or PV data, unmarked data or other cluster | No Query |
| `cloud-platform-engineers` only | Application, Kubernetes and monitoring on all configured CP clusters, live and non-live, including namespace-less node, API server and PV data marked `is_alloy="false"`; no Alloy, unmarked data or unrelated controls | No Query |
| OP Admin, then OP Admin also in `cloud-platform-engineers` | All canaries including Alloy and controls for both identities | Unrestricted, including the default source |
| Unrelated Viewer, Editor or ungranted team | No Query | No Query |

If `cp3-traces` stays Admin-only because the toggle is absent, `test-webops`
and engineers expect **No Query** on it. Record the reviewed revision, all three signals, inventory, time window, expected
and actual results without log contents or credentials in an OP-approved issue or PR.
If any result differs, contain access and leave collection off. Otherwise
follow the [OCTO activation procedure](../../../cloud-platform/README.md#before-enabling-either-signal).
Repeat after changes to sources, teams, labels or permissions.

## Tenant configuration

`grafana-cloud-tenant-environment-configurations.tf` lists each environment's
tenants and the AWS accounts they own, keyed by account name. The
`modules/grafana-cloud/tenant-configuration` module applies the defaults and
validates the configuration. An account with no settings gets a CloudWatch data
source. PDC is opt-in, for accounts with private data sources to query:

```hcl
tenant_configuration = {
  "team-a" = {
    github_team = "team-a" # optional: gives the tenant a Grafana team and folder
    aws_accounts = {
      "team-a-development" = {}
      "team-a-production" = {
        pdc_enabled         = true # also set grafana_cloud.pdc_agent.enabled in the tenant module
        shared_with_tenants = ["team-b"]
        cloudwatch          = { custom_namespaces = ["ECS/ContainerInsights", "CWAgent"] }
        xray                = { enabled = true }
        amazon_prometheus   = { workspace_id = "ws-..." }
      }
    }
  }
  "team-b" = {
    github_team = "team-b"
  }
}
```

| Account setting | Default | Effect |
| --- | --- | --- |
| `pdc_enabled` | `false` | Opt in to a PDC network and token for the account, for private data sources. Must match the tenant module's `grafana_cloud.pdc_agent.enabled` |
| `shared_with_tenants` | `[]` | Other tenants whose teams can also query the account's data sources |
| `cloudwatch.enabled` | `true` | `<account>-cloudwatch` data source |
| `cloudwatch.custom_namespaces` | `[]` | Custom metric namespaces, one per item |
| `xray.enabled` | `false` | `<account>-xray` data source. Opt in: Grafana Cloud Tempo is the preferred trace store |
| `amazon_prometheus` | unset | `<account>-amp` data source for the workspace: `workspace_id`, and `region` (default `eu-west-2`) |

The configuration is rejected if an account is listed under more than one
tenant, if `shared_with_tenants` names the owning tenant or a tenant that isn't
in the configuration, if a custom namespace isn't a single CloudWatch namespace,
or if the workspace ID or region is malformed.

## Private Data Source Connect (PDC)

`grafana-cloud-pdc-accounts.tf` creates, for each AWS account in
`grafana-cloud-tenant-environment-configurations.tf` with `pdc_enabled = true`
(opt-in, matching the tenant module's `grafana_cloud.pdc_agent.enabled`):

- a PDC network named `<stack slug>-<account name>`
- a customer managed KMS key, aliased `alias/grafana-cloud-pdc-<account name>`
- a `grafana-cloud/pdc/<account ID>` secret; Terraform owns the metadata, not the token value

Networks are per account, not per tenant. PDC load-balances across every agent in
a network, so every agent must reach the same targets, and a tenant's accounts
sit in different VPCs. An account can belong to only one tenant.

The agents run in the tenant accounts and are deployed by the tenant module, which
derives the secret ARN from this account's ID and the tenant account ID, so the
secret name must not change. The secret and KMS key policies allow only that
account's `grafana-pdc-agent-execution` role to read the token. The tenant module
also gives that role an identity policy allowing `secretsmanager:GetSecretValue`
on the secret and `kms:Decrypt` on the key. Restart the agent service after the
token changes, because ECS reads the secret at task start.

The `grafana_cloud_pdc_accounts` output gives each account's ID, PDC network ID
and token secret ARN, keyed by account name.

PDC agents are not deployed from this environment. The tenant module provides them,
together with the networking for each shared VPC.

Every PDC opt-in follows the same sequence: the central apply invokes the rotator
to issue the first `AWSCURRENT` token; the tenant starts its agents; an hourly
readiness check enrols the secret in native 30-day rotation only when stable ECS
agents are connected to that account's Grafana network. No team member supplies
a token, and Terraform does not own the rotation schedule. See the
[PDC token rotation runbook](pdc-token-rotation.md) for
[onboarding a new account](pdc-token-rotation.md#first-issuance-for-a-new-opt-in),
[moving older 90-day schedules to 30 days](pdc-token-rotation.md#move-existing-schedules-to-30-days)
and the [retired development accounts](pdc-token-rotation.md#retired-accounts).

Development's PDC accounts are Sprinkler, Cooker and Cloud Platform development.
Cloud Platform preproduction, nonlive and live, and all eight Container Platform
accounts, use the production stack; see the
[rollout order](pdc-token-rotation.md#new-environment-rollout).

Grafana Cloud management API calls, browser access and alert notifications
go over public HTTPS.

## AWS data sources

`grafana-cloud-data-sources.tf` calls `modules/grafana-cloud/aws-account-data-sources`
for each account in the tenant configuration, creating the data sources that
the account enables:

| Data source | Type | Plugin |
| --- | --- | --- |
| `<account>-cloudwatch` | `cloudwatch` | Core |
| `<account>-xray` | `grafana-x-ray-datasource` (AWS Application Signals) | Installed when an account enables X-Ray |
| `<account>-amp` | `grafana-amazonprometheus-datasource` (Amazon Managed Service for Prometheus) | Installed when an account sets `amazon_prometheus` |

The names match the Amazon Managed Grafana data sources, so dashboards can move
by name. Grafana generates the UIDs. The data sources are keyed by account, so
moving an account to another tenant only changes who can query them. Plugin
versions are pinned in `grafana-cloud-data-sources.tf`.

The data sources use Grafana Assume Role. Grafana Cloud's AWS account
(`008923505280`) assumes the account's `grafana-cloud` role, which the tenant
module creates with `CloudWatchReadOnlyAccess`, `AWSXrayReadOnlyAccess` and
`AmazonPrometheusQueryAccess`. The external ID is this environment's stack ID.
Grafana sets it, and it can't be configured. The data sources set
`usePerDatasourceExternalId`, or `sigV4UsePerDatasourceExternalId` for Amazon
Managed Service for Prometheus, to `false`. This stops Grafana generating an
external ID per data source, which the role wouldn't trust.

The CloudWatch data source links trace IDs in logs to the account's X-Ray data
source, when there is one. Amazon Managed Service for Prometheus uses its own
plugin, which signs requests with SigV4, because SigV4 in the core Prometheus
data source is deprecated.

These are AWS APIs, not services in the VPC, so the data sources don't use PDC.

### Observability Platform accounts

`observability-platform.tf` calls the tenant module without setting
`grafana_cloud.stack`, so in both environments the Observability Platform
account's `grafana-cloud` role trusts the module's default, the production
stack. The development configuration therefore sets
`cloudwatch = { enabled = false }` for `observability-platform-development`.
Set the stack in that module call before turning its data sources on.

## Teams, permissions and sharing

`grafana-cloud-sso.tf` creates a Grafana team and folder for each tenant with a
`github_team`, synced from that GitHub team. The `team_uid` output of
`modules/grafana-cloud/team` identifies the team in label-based access control
rules.

Each AWS data source has one `grafana_data_source_permission`, which grants
Query to the owning tenant's team and to the teams of the tenants in
`shared_with_tenants`. It is authoritative: it removes Grafana's default Viewer
and Editor access, so no other users can query the data source. Admins keep
access, including the platform team and the Terraform service account. If none
of those tenants has a team, only Admins and any matching platform
team can query the data source.

In development and production, GitHub SSO also admits the Ministry of Justice
`modernisation-platform` and `cloud-platform` GitHub teams. They have no basic
Grafana role (so no inherited Viewer access to Grafana Cloud's preconfigured
data sources), and get the Explorer role to open Explore and Drilldown.
`observability-platform` membership still takes precedence and grants Admin.

The two teams can query the shared `ministryofjustice-github` data source and
the AWS data sources for already-onboarded accounts whose canonical
`modernisation-platform/environments/<stem>.json` declares that account:

| GitHub team | `.tags.application` |
| --- | --- |
| `modernisation-platform` | exactly `modernisation-platform` |
| `cloud-platform` | exactly `cloud-platform`, or starts with `container-platform-` |

Terraform reads only the definitions needed for configured accounts, takes
account names from the filename and `.environments[].name`, and grants nothing
for missing or unmatched ownership. The match changes permissions at the next
Terraform reconciliation; it does not create data sources or onboard accounts.
Existing AWS tenant grants and sharing still apply, and configured tenant teams
retain Query on the shared GitHub source. GitHub queries use the stack's shared
GitHub App installation; Grafana permissions do not filter results by the
signed-in user's GitHub repository access. Production's onboarded AWS accounts are
the Cloud Platform and Container Platform accounts in the `cloud-platform` tenant,
which has no `github_team`: the `cloud-platform` team can query their data sources
and the `modernisation-platform` team can query the GitHub source but no AWS sources.
Managing the GitHub source's permissions removes its default Viewer and Editor
grants in both stacks; Admins retain access.

## CloudWatch (Grafana Assume Role)

`grafana-cloud-cloudwatch.tf` creates the `grafana-cloud-cloudwatch` IAM role
with `CloudWatchReadOnlyAccess`. Grafana Cloud's AWS account (`008923505280`)
can assume it only with this environment's stack ID as the external ID. This
pilot role is in the Observability Platform account only. The AWS data sources
above don't use it. Retire it once this account's tenant module `grafana-cloud`
role trusts the right stack (see [Observability Platform accounts](#observability-platform-accounts)).

CloudWatch is an AWS API, not a service in the VPC, so CloudWatch data sources
don't use PDC. In the data source, set **Authentication Provider** to
**Grafana Assume Role**, **Assume Role ARN** to the
`grafana_cloud_cloudwatch_role_arn` output, and **Default Region** to
`eu-west-2`. Leave **Private data source connect** unset.
