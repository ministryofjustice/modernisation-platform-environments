# Service Runbook

<!-- This is a template that should be populated by the development team when moving to the modernisation platform, but also reviewed and kept up to date.
To ensure that people looking at your runbook can get the information they need quickly, your runbook should be short but clear. Throughout, only use acronyms if you’re confident that someone who has just been woken up at 3am would understand them. -->

_If you have any questions surrounding this page please post in the `#team-name` channel._

## Mandatory Information

### **Last review date:**

<!-- Adding the last date this page was reviewed, with any accompanying information -->

### **Description:**

<!-- A short (less than 50 word) description of what your service does, and who it’s for.-->

### **Service URLs:**

<!--  The URL(s) of the service’s production environment, and test environments if possible-->

### **Incident response hours:**

<!-- When your service receives support for urgent issues. This should be written in a clear, unambiguous way. For example: 24/7/365, Office hours, usually 9am-6pm on working days, or 7am-10pm, 365 days a year. -->

### **Incident contact details:**

<!-- How people can raise an urgent issue with your service. This must not be the email address or phone number of an individual on your team, it should be a shared email address, phone number, or website that allows someone with an urgent issue to raise it quickly. -->

### **Service team contact:**

<!-- How people with non-urgent issues or questions can get in touch with your team. As with incident contact details, this must not be the email address or phone number of an individual on the team, it should be a shared email address or a ticket tracking system.-->

### **Hosting environment:**

Modernisation Platform

<!-- If your service is hosted on another MOJ team’s infrastructure, link to their runbook. If your service has another arrangement or runs its own infrastructure, you should list the supplier of that infrastructure (ideally linking to your account’s login page) and describe, simply and briefly, how to raise an issue with them. -->

## Optional

### **Other URLs:**

<!--  If you can, provide links to the service’s monitoring dashboard(s), health checks, documentation (ideally describing how to run/work with the service), and main GitHub repository. -->

### **Expected speed and frequency of releases:**

<!-- How often are you able to release changes to your service, and how long do those changes take? -->

### **Automatic alerts:**

<!-- List, briefly, problems (or types of problem) that will automatically alert your team when they occur. -->

### **Impact of an outage:**

<!-- A short description of the risks if your service is down for an extended period of time. -->

### **Out of hours response types:**

<!-- Describe how incidents that page a person on call are responded to. How long are out-of-hours responders expected to spend trying to resolve issues before they stop working, put the service into maintenance mode, and hand the issue to in-hours support? -->

### **Consumers of this service:**

<!-- List which other services (with links to their runbooks) rely on this service. If your service is considered a platform, these may be too numerous to reasonably list. -->

### **Services consumed by this:**

<!-- List which other services (with links to their runbooks) this service relies on. -->

### OCTO non-live Grafana Alloy pilot

The standalone Alloy Deployment is independent of ADOT, AMP and Fluent Bit.
Both switches in [`business_units.octo.alloy_pilot.nonlive`](business-units.json)
are enabled only for `container-platform-octo-nonlive`. Record the
[pilot access checks](https://github.com/ministryofjustice/observability-platform/issues/367)
before merging the activation change.
The destination is the **production** Observability Platform (OP) Grafana
Cloud stack `mojobservabilityproduction` (`1907875`). The cluster currently
holds test data. Obtain
[DPIA approval](https://github.com/ministryofjustice/observability-platform/issues/354)
**before introducing any live data**, regardless of the Grafana Cloud stack.

- `pod_logs`: **original, unredacted lines** from containers across all
  namespaces via the Kubernetes pod log API. This includes application,
  system, monitoring and Alloy pods, not host files or managed control-plane
  logs. The service account can list/watch pods and namespaces; only logs
  add get on pods and `pods/log`. No Secret or node access.
- `pod_metrics`: one 60-second scrape of the existing
  `monitoring/kube-state-metrics` Service, not cAdvisor, node-exporter or
  application endpoints. The switch includes the workload and infrastructure
  state below, not measured CPU or memory usage.

The workspace sets `cluster`; Kubernetes supplies `namespace`, `pod` and
`container` (logs). The entire dedicated `grafana-alloy` namespace, including
the init container, is marked `is_alloy="true"`; all other logs get `"false"`.
Do not move the collector to a workload namespace. `service_name` prefers
`app`, then `app.kubernetes.io/name`, controller or pod name. It is for
display only. Namespace labels `container-platform/{bu,product,environment,is-production,owner}`
provide `business_unit`, `product`, `environment`, `is_production`, `owner`
where present. System pods need not have tenant labels. Neither log contents
nor application labels confer access.

#### Mimir metric scope

| Scope | Selected kube-state-metrics families |
| --- | --- |
| Pods | `kube_pod_status_phase`, `kube_pod_status_ready` |
| Regular and init containers | `kube_pod_container_` and `kube_pod_init_container_` with `status_ready`, `status_restarts_total`, `status_waiting_reason` (only `CrashLoopBackOff` and `ImagePullBackOff`), `resource_requests` and `resource_limits` (CPU cores and memory bytes only) |
| Deployments | `kube_deployment_spec_replicas` and `kube_deployment_status_replicas_{available,unavailable,ready,updated}` |
| Jobs | `kube_job_complete` and `kube_job_failed` conditions, not counts of constituent pods |
| Storage | `kube_persistentvolumeclaim_status_phase` and `kube_persistentvolume_status_phase` |
| Nodes | `kube_node_status_condition`, including Ready and pressure conditions |

Alloy removes supplied access labels, annotations and `label_*` before
enrichment. Public-preview `prometheus.enrich` matches pod samples to
discovery by workload namespace, pod and UID, then drops UID. For Deployments,
Jobs and PVCs it matches the workload namespace to the immutable
`kubernetes.io/metadata.name` label on namespaces listed from the Kubernetes
API once a minute. This uses existing list permission and works even with no
running pods. Unmatched objects are dropped. Nodes and PVs carry their
native object and status labels plus `cluster`, never a namespace or tenant.

#### Before enabling either signal

1. Leave **both off** through the [OP production bootstrap](../observability-platform/docs/grafana-cloud/overview.md#octo-alloy-first-issuance).
   OP must confirm the writer and both readers are current and complete the
   [mandatory Grafana access checks](../observability-platform/docs/grafana-cloud/overview.md#pre-collection-access-checks)
   for **both Loki and Mimir** using controlled, non-sensitive canaries
   before any cluster data flows. Loki permissions do not protect Mimir.
   No evidence or any unexpected access means **stop**.
2. Confirm the Kubernetes context and check the tenant metadata with
   `kubectl get ns jake-hello-world-dev jake-hello-world-staging --show-labels`.
   Expect `octo`, `jake-hello-world`, `dev`/`staging`, `false`, `cloud-platform`
   respectively. Check the dedicated Alloy namespace is reserved for this collector.
3. Run the following from an OCTO non-live **pod on Alloy's network path**.
   Expect private addresses in `10.20.240.0/20` and HTTP 200 with valid TLS for
   both. The centralised-endpoints Route 53 Profile association and node route
   tables do not prove pod connectivity. Stop on public resolution or failure.

   ```sh
   for host in mimir-prod-55-cortex-gw.eu-west-2.vpce.grafana.net loki-prod-035-cortex-gw.eu-west-2.vpce.grafana.net; do
     getent ahostsv4 "$host"
     curl -fsS -o /dev/null -w '%{http_code}\n' "https://$host/"
   done
   ```

4. In a separate reviewed change set `access_verification` to the OP-approved
   evidence URL (GitHub issue or PR in `ministryofjustice/observability-platform`
   or `ministryofjustice/modernisation-platform-environments`, optionally an
   `#issuecomment-<number>`). Terraform checks the URL format, not the evidence:
   reviewers must confirm the checks cover both signals and still apply.
   Enable `pod_logs`, `pod_metrics`
   or both. Expect six additions only in OCTO non-live; apply `cluster-components`.

#### After activation

Check `kubectl -n grafana-alloy rollout status deployment/grafana-alloy`,
repeat the pod network checks and monitor API load, collector memory, dropped
entries, write errors and ingestion volume. Pod Identity loads the writer and
the two user IDs from the secret and its tags into memory-backed storage at
pod start. Do not print the token. Check the enabled signals as OP in Explore:

```logql
{cluster="container-platform-octo-nonlive",namespace=~".+"}
```

```promql
count by (cluster, namespace, business_unit, product, environment, is_production, owner, service_name) (kube_pod_status_phase{cluster="container-platform-octo-nonlive"} == 1)
```

On `cp3-metrics`, start with the current series count by family. It depends
on the cluster inventory, configured resources and current conditions;
22 possible metric names do not mean 22 active series. Compare with OP's
usage view over time. Run the following expressions individually:

```promql
count by (__name__) ({cluster="container-platform-octo-nonlive",__name__=~"kube_.+"})
kube_pod_status_ready{cluster="container-platform-octo-nonlive",condition="true"}
{cluster="container-platform-octo-nonlive",__name__=~"kube_pod_(init_)?container_status_(ready|restarts_total)"}
{cluster="container-platform-octo-nonlive",__name__=~"kube_pod_(init_)?container_status_waiting_reason",reason=~"CrashLoopBackOff|ImagePullBackOff"} == 1
{cluster="container-platform-octo-nonlive",__name__=~"kube_pod_(init_)?container_resource_(requests|limits)",resource=~"cpu|memory"}
kube_deployment_spec_replicas{cluster="container-platform-octo-nonlive"} - kube_deployment_status_replicas_available{cluster="container-platform-octo-nonlive"}
{cluster="container-platform-octo-nonlive",__name__=~"kube_job_(complete|failed)",condition="true"} == 1
kube_node_status_condition{cluster="container-platform-octo-nonlive",condition="Ready",status="true"}
{cluster="container-platform-octo-nonlive",__name__=~"kube_persistentvolume(claim)?_status_phase"} == 1
```

Check `job_name` and `condition` on completed or failed Jobs, and `resource`
and `unit` separately for requests and limits. Empty results can be correct
for absent objects, unset resources or no back-offs. Verify an empty
Deployment's namespace metadata and that nodes and PVs have no tenant labels.

Compare with pods and namespace metadata, including both Jake namespaces,
system and monitoring. Verify `is_alloy` and repeat the access checks. For
unexpected visibility, stop ingestion and restrict the affected source
immediately: stopping collection does not remove historical logs. To roll back,
set both switches to `false`, clear `access_verification` and apply CP3.
Contact OP for 401/403 responses or immediate revocation on suspected exposure.
All three tokens expire after 30 days even if collection stays off. Rotation is
separate follow-up work, not provided by the PDC rotator.

For local checks run `terraform -chdir=cluster-components init -backend=false`
to cache providers, then `python3 cluster-components/tests/run_alloy_plan_tests.py`
and `python3 cluster-components/tests/run_alloy_tests.py` from this directory
with Terraform and Alloy 1.23.0 on `PATH`. The tests use mock providers and
local echo receivers, not live services.

### Grafana Cloud Private Data Source Connect

The `network` component owns the Observability Platform (OP) tenant module for
all twelve CP3 workspaces: `cloud-platform-{development,preproduction,nonlive,live}`
and `container-platform-{octo,laa,hmpps,cd}-{nonlive,live}`. Do not deploy the
tenant module from another component in these accounts: its IAM roles, ECS
cluster and service have fixed account-wide names.

#### Grafana Cloud stacks

`local.pdc_tenant_workspaces` in
[`network/observability_platform.tf`](network/observability_platform.tf) maps
every workspace to its Grafana Cloud stack and whether the tenant is enabled.
All twelve are enabled, so every CP3 account runs a PDC agent. The OP account
is derived from the stack (`observability-platform-<stack>`), so an account's
token secret, KMS key, restarter-role trust and stack always come from the same
OP environment.

| Workspace | Grafana Cloud stack | OP account | Tenant |
| --- | --- | --- | --- |
| `cloud-platform-development` | development | `observability-platform-development` | Enabled |
| `cloud-platform-{preproduction,nonlive,live}` | production | `observability-platform-production` | Enabled |
| `container-platform-{octo,laa,hmpps,cd}-nonlive` | production | `observability-platform-production` | Enabled |
| `container-platform-{octo,laa,hmpps,cd}-live` | production | `observability-platform-production` | Enabled |

CP3 uses Grafana Cloud only, so the tenant module (v3.2.0) runs with
`enable_amazon_managed_grafana = false` and creates no Amazon Managed Grafana
`observability-platform` role. Grafana Cloud reaches each account through the
module's `grafana-cloud` role, which has CloudWatch, Amazon Managed Service for
Prometheus query and X-Ray read access.

The **whole module** is gated on `enabled`: a disabled workspace would create no
tenant IAM roles, policy attachments or PDC resources. Each account must match
an account with `pdc_enabled = true` in the same stack's
[OP tenant configuration](../observability-platform/grafana-cloud-tenant-environment-configurations.tf),
which also creates its CloudWatch data source and its `grafana-cloud/pdc/<account ID>`
token secret. Do not add CloudWatch data sources for accounts without the
tenant module: they would reference the missing `grafana-cloud` role.

The module's `moved` block preserves existing resources in enabled workspaces
when adding its count index. Never disable an account or change its stack:
either would destroy or replace its tenant resources. If a workspace already has
tenant resources in state from another component, stop and reconcile their
ownership before deployment rather than approving a destroy. Never import
resources owned by another component.

The PDC service runs the module's default three Fargate tasks in
`module.cluster_vpc.private_subnets`, not the Transit Gateway attachment or pod
subnets. Private data-source targets default to the account's primary VPC CIDR
on TCP 443; the current development OpenSearch domain is public, so it is not a
private target. No private Grafana data source is created by this module.
The module also allows outbound TCP 22 and 443 to `0.0.0.0/0` for Grafana and AWS
APIs and image retrieval, so `allowed_targets` is additive, not a restrictive
data-source allowlist. Existing Transit Gateway egress provides the Docker Hub
image-pull path. Both stacks use the same Grafana Cloud cluster, so the same
PDC PrivateLink endpoints serve either stack.

#### Rollout order

`cloud-platform-development` uses the development stack, which OP already
supports, so its apply only needs the OP development checks below. The eleven
production-stack accounts are enabled in the same change and **must not be
deployed until both of these hold**:

1. **OP production PDC is applied for all eleven accounts.** OP production
   supports PDC (rotator, enrolment, alerts and tenant configuration), and each
   account has `pdc_enabled = true` in the production tenant configuration.
   Using metadata only (never retrieve the token), each account's bootstrap
   journal is `completed`, its secret has a single version labelled only
   `AWSCURRENT`, and its enrolment rule, target, Lambda permissions and delivery
   alarm exist.
2. **The CP3 private-subnet preflight passes** in the accounts. From their
   private subnets, the hub DNS names resolve to the shared endpoints, TLS on
   443 and TCP on 22 connect, and the agent image can be pulled.

Planning does not depend on OP production: the tenant module only reads the
account's own region, identity and private subnet, and builds the OP token
secret ARN and restarter trust from the OP production account ID. The
agents, however, cannot start without their token secrets, so **merging before
OP production is applied leaves the agents failing and retrying**. This
matters most for the `container-platform-*` workspaces, whose network applies
run on merge without an approval gate. The central token rotator has a
reserved concurrency of one, so expect the eleven enrolments to be serialised.
Confirm OP production copes with that, and watch each account's
enrolment reach `enrolled` (first rotation done, agents reconnected) rather
than waiting for the one-day pending alert.

If the mapping ever needs to change, update `DEVELOPMENT_STACK` in
[`network/tests/run_pdc_tenant_tests.py`](network/tests/run_pdc_tenant_tests.py)
and run it:

```bash
python3 terraform/environments/cloud-platform/network/tests/run_pdc_tenant_tests.py
```

It plans the real gate in all twelve workspaces against a mocked AWS provider,
without a backend or credentials. Every workspace must plan exactly 18 tenant
creates and no Amazon Managed Grafana resources, with its stack's OP account
and stack ID (so its token secret, KMS access and restarter trust all use that
account), three private Fargate tasks and the VPC primary CIDR target.

#### Apply order

The OP and CP3 workflows run independently. OP and `cloud-platform-*` applies
require GitHub environment approval; the eight `container-platform-*` network
applies do not. These gates therefore apply to **apply approvals as well as
merges**. Never approve an older run's apply after a newer run for the same
environment.

| Account | Workflow | Network apply environment | Approval |
| --- | --- | --- | --- |
| `cloud-platform-development` | `cloud-platform.yml`, on the pull request and on `main` | `cloud-platform-development-network` | Required |
| `cloud-platform-{preproduction,nonlive,live}` | `cloud-platform.yml`, on `main`, in parallel | `cloud-platform-<environment>-network` | Required |
| `container-platform-*` (from [`accounts.json`](accounts.json)) | `container-platform.yml`, on `main`, in parallel | `<account name>-network` | None |

Outside development, each account's network job runs after its root job. An
apply job only runs when its plan has changes. Pull requests only plan the
preproduction, nonlive, live and `container-platform-*` accounts. Merging this
change therefore applies the tenant module to all eleven production-stack
accounts at once, and the eight `container-platform-*` applies run
immediately with no approval gate.

Before merging, for the eleven production-stack accounts:

1. Confirm the shared endpoint hub from
   [ministryofjustice/modernisation-platform#14437](https://github.com/ministryofjustice/modernisation-platform/pull/14437)
   and its DNS-name correction,
   [ministryofjustice/modernisation-platform#14446](https://github.com/ministryofjustice/modernisation-platform/pull/14446),
   are applied. From CP3 private subnets,
   `pdc-grafana-datasources-api.eu-west-2.vpce.grafana.net` and
   `pdc-grafana-datasources.eu-west-2.vpce.grafana.net` must resolve to the hub
   endpoints and accept TCP 443 and 22 respectively. CP3 already associates
   the hub's Route 53 Profile and routes `10.20.240.0/20` through the Transit Gateway.
2. Apply the OP production change. Its apply bootstraps each
   `grafana-cloud/pdc/<account ID>` secret in the production OP account through
   the central token rotator. Do not apply it while any existing account's
   rotation step is in flight. Using metadata only (never retrieve the token),
   confirm for every account that:
   - its bootstrap journal is `completed`
   - its secret has a single version, labelled only `AWSCURRENT`
   - its enrolment rule, target, Lambda permissions and delivery alarm exist

   See the [PDC token lifecycle runbook](../observability-platform/docs/grafana-cloud/pdc-token-rotation.md).
3. Merge this change. The eight `container-platform-*` network applies run
   immediately; approve each `cloud-platform-{preproduction,nonlive,live}`
   network apply (`cloud-platform-development`'s apply is approved on the pull
   request once its OP development checks hold). Confirm
   three running tasks and connected agents in each account's Grafana PDC
   network, and that each enrolment reaches `enrolled` (first rotation done,
   agents reconnected). Check the agent logs and image retrieval if tasks do not
   start. Pending enrolment alerts after one day, so do not leave bootstrapped
   accounts without agents.

### **Restrictions on access:**

<!-- Describe any conditions which restrict access to the service, such as if it’s IP-restricted or only accessible from a private network.-->

### **How to resolve specific issues:**

<!-- Describe the steps someone might take to resolve a specific issue or incident, often for use when on call. This may be a large amount of information, so may need to be split out into multiple pages, or link to other documents.-->
