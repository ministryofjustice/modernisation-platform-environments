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

Alloy runs independently of ADOT, AMP and Fluent Bit. Both switches in
[`business_units.octo.alloy_pilot.nonlive`](business-units.json)
are enabled only for `container-platform-octo-nonlive`. Record the
[pilot access checks](https://github.com/ministryofjustice/observability-platform/issues/367)
before merging the activation change.
The destination is the **production** Observability Platform (OP) Grafana
Cloud stack `mojobservabilityproduction` (`1907875`). The cluster currently
holds test data. Obtain
[DPIA approval](https://github.com/ministryofjustice/observability-platform/issues/354)
**before introducing any live data**, regardless of the Grafana Cloud stack.

Mimir and Loki collect cluster and application metrics, pod logs, Kubernetes
events, probe results, Envoy Gateway metrics, in-cluster OTLP, Alloy telemetry
and structured pod context. Unlike ADOT, Alloy requires tenant applications to
annotate their pods, not just a Service.
Grafana Cloud Traces receives OTLP traces pushed by in-cluster pods.
Only Grafana Admins have user access to traces.

#### How it is built

The collection logic comes from Grafana's
[Kubernetes Monitoring Helm chart](https://github.com/grafana/k8s-monitoring-helm)
(`k8s-monitoring` 4.6.4), so the data carries the chart's standard job labels
and works with Grafana Cloud's Kubernetes Monitoring app. Terraform renders the
chart with `data "helm_template"` and keeps only the generated Alloy
configuration (`grafana-alloy.tf`):

- **alloy-operator is not deployed.** Its default ClusterRole can create,
  change and delete Secrets, ConfigMaps and workloads cluster-wide and holds
  RBAC `bind` and `escalate`, which is effectively cluster-admin. Each
  collector runs from the plain `grafana/alloy` chart (1.17.0, Alloy v1.23.0)
  with its own least-privilege ClusterRole.
- **The chart's destinations are discarded.** Every feature forwards instead
  to [`templates/grafana-alloy/trusted.alloy.tftpl`](cluster-components/templates/grafana-alloy/trusted.alloy.tftpl),
  which applies the trusted labels and writes to Grafana Cloud over
  PrivateLink with the existing Pod Identity credential flow. The chart's
  destinations would read Kubernetes Secrets.
- **Reviewed edits.** Terraform changes the rendered text in exactly these
  places, and the plan fails if any expected text is not found the expected
  number of times, so a chart upgrade cannot silently change them:
  - kubelet, cAdvisor, resource and probe scrapes verify the kubelet serving
    certificate against the cluster CA (the chart skips verification);
  - every other `insecure_skip_verify = true` becomes `false`;
  - annotated HTTP and HTTPS scrapes use `honor_labels = false` and
    `follow_redirects = false`, so applications cannot replace the discovered
    namespace or redirect a scrape to a different workload;
  - each node collector watches only its own node's pods;
  - Alloy's metrics and the chart's self-reporting go to the Alloy-only stage.

| Collector | Kind | Collects |
| --- | --- | --- |
| `alloy-node` | DaemonSet, every node | That node's kubelet (`/metrics`, `/metrics/resource`, `/metrics/probes`), cAdvisor and node-exporter; logs of that node's pods |
| `alloy-cluster` | StatefulSet, 2 replicas, clustered | All KSM families, the API server, annotated pods and platform Services (including Envoy Gateway) and every collector's own metrics |
| `alloy-events` | Deployment, 1 replica | Kubernetes events, once |
| `alloy-receiver` | Deployment, 2 replicas, ClusterIP Service only | OTLP metrics, logs and traces pushed by in-cluster pods |

Every collector pod has `app.kubernetes.io/name: alloy` and
`app.kubernetes.io/instance: <collector>`. Only `alloy-cluster` scrapes
application pods.

**Pod logs** use the Kubernetes pod log API, not node files. Reading
`/var/log/pods` needs `hostPath` mounts, which the restricted pod security
standard forbids, and Gatekeeper's `user-ns-require-psa-label` constraint
requires `restricted` on `grafana-alloy`. Each node's collector streams only
its own node's pods, so API connections are spread across nodes. Node files
would need a Gatekeeper exclusion in `container-platform-terraform-gatekeeper`
and the `privileged` pod security standard on `grafana-alloy`. Journald,
managed control-plane and Auto Mode component logs are not collected: the API
server audit log is in CloudWatch and Auto Mode component logs are vended to
CloudWatch and S3. Fluent Bit's `kube-apiserver-audit.log` and `ipamd.log`
tail inputs find no such files on Auto Mode nodes.

| Job | Source | Notes |
| --- | --- | --- |
| `integrations/kubernetes/kube-state-metrics` | `monitoring` KSM pods, port `http` | Every family. `label_*` and `annotation_*` are dropped. |
| `integrations/kubernetes/kubelet`, `/resources`, `/probes`, `/cadvisor` | The node's kubelet at `<node IP>:10250` | HTTPS with the service account token, verified against the cluster CA by node IP. All metric families. cAdvisor keeps pod-level series and `overlay_*` devices for container writable-layer usage. It still excludes `tmpfs` and host-side `eni*` interfaces. |
| `integrations/kubernetes/kube-apiserver` | Each `default/kubernetes` `https` endpoint | Verified against the cluster CA as `kubernetes`. Every metric. |
| `integrations/node_exporter` | The node's `monitoring` node-exporter pod, port `metrics` | Every metric except `ramfs`/`tmpfs` filesystems. |
| `integrations/alloy` | Every collector, port `http-metrics`, only in `grafana-alloy` | Every metric, marked as Alloy's. |
| `integrations/kubernetes/kubernetes_monitoring_telemetry` | The chart's version and feature metadata | Marked as Alloy's. |
| Job annotation, app label or target name | Running, ready pods and platform Services annotated `prometheus.io/scrape: "true"` | See below. |
| `integrations/kubernetes/eventhandler` | Kubernetes events (logs) | Every namespace. |
| OTLP `service.name` | OTLP/gRPC `:4317` and OTLP/HTTP `:4318` | See below. |

#### Application metrics

**App teams:** put `prometheus.io/scrape: "true"` on the pod template and
name the container port `metrics`. Alloy ignores tenant Service annotations:
a Service can point outside its namespace. An explicit `prometheus.io/port`
selects one port per pod, even with multiple containers. The job comes from
`k8s.grafana.com/job`, then `app.kubernetes.io/name`, then `app`. Otherwise
Alloy uses the pod name for an explicit port or the container name for the
named port.

Only platform-managed namespaces listed in `alloy_service_namespaces` in
[`grafana-alloy.tf`](cluster-components/grafana-alloy.tf) can opt in through
a Service. Alloy scrapes `prometheus.io/port` or, if omitted, every Service
port. It ignores `ExternalName` Services everywhere. Dedicated jobs cover
KSM and node-exporter in `monitoring`; other annotated targets there do not
need app labels.

Both pod and Service scrapes honour `prometheus.io/path` (default `/metrics`)
and `prometheus.io/scheme`. Use the final URL path: Alloy does not follow
redirects or send its token to applications. HTTPS targets must present a
certificate trusted by the system roots.

CP3 application namespaces deny ingress by default (`app-baseline`). The
`grafana-alloy-app-metrics` `ClusterNetworkPolicy`
(`grafana-alloy-network-policy.tf`, Admin tier, priority 100) admits only
`alloy-cluster` pods, only to container ports named `metrics`, in namespaces
labelled `container-platform/managed-by: app-baseline`. The `prometheus.io/port`
annotation alone is not enough there. OTLP push needs no change in the
application namespace.

Envoy Gateway proxies (`/stats/prometheus` on 19001) and the controller (19001)
are annotated by Envoy Gateway and scraped with `namespace="envoy-gateway-system"`,
so only engineers see them. Envoy access logs use Envoy Gateway's default text
format on stdout and are collected as pod logs.

Prometheus Operator ServiceMonitor and PodMonitor CRDs are not installed by
this repository, so Alloy does not discover them.

#### OTLP

Pods can push OTLP metrics, logs and traces to
`alloy-receiver.grafana-alloy.svc:4317` (gRPC) or `:4318` (HTTP). The chart's
`applicationObservability` feature is not used: the Kubernetes attributes
processor keeps attributes a client supplies, and the feature identifies pods
from client-supplied attributes. Instead Alloy:

1. deletes every client-supplied `k8s.*`, `loki.*` hint and access attribute,
   from resources, data points, log records, trace instrumentation scopes,
   spans and span events;
2. identifies the sending pod only from the connection's source IP;
3. drops anything that does not match a pod;
4. sets `namespace` from the matched pod, and `pod` on metrics and traces.

Traces go to Grafana Cloud Traces through the PrivateLink OTLP gateway
(`prod-gb-south-1-otlp-gateway.eu-west-2.vpce.grafana.net`, OTLP/HTTP on 443),
authenticated as the OP production stack (`1907875`) with the existing writer
token, which OP gives `traces:write`. The gateway is Grafana's recommended
OTLP path and uses the stack ID, a reviewed constant, so neither the secret's
tags nor the credential init container change. The PrivateLink Tempo endpoint
would need the Tempo tenant ID added to the secret. Traces are accepted
whenever `alloy-receiver` runs; OP stops trace ingestion by removing
`traces:write` from the CP3 writer policy.

Alloy v1.23 also builds a server authenticator from the gateway credentials
component. An empty `htpasswd` file gives it a source that rejects every
request; only the exporter uses it.

#### Permissions

One ClusterRole per collector, read-only, with no Secret or ConfigMap access,
wildcard or `nodes/proxy`. `get` on `nodes/proxy` can be abused to run
commands in pods through the kubelet. The kubelet authorises direct
`/metrics/*` requests as `nodes/metrics`.

| Collector | Grants |
| --- | --- |
| `alloy-node` | `namespaces`, `pods` list/watch; with `pod_metrics`: `nodes` list/watch, `nodes/metrics` get; with `pod_logs`: `pods`, `pods/log` get |
| `alloy-cluster` | `namespaces`, `pods`, `services`, `discovery.k8s.io/endpointslices` list/watch; non-resource `/metrics` get |
| `alloy-events` | `namespaces`, `events` list/watch |
| `alloy-receiver` | `namespaces`, `pods`, `apps/replicasets` list/watch |

Each collector's NetworkPolicy admits Alloy's HTTP port only from
`alloy-cluster`, and OTLP only on `alloy-receiver`. `prometheus.enrich` and
`loki.enrich` are public preview, so Alloy runs at
`--stability.level=public-preview`. Experimental components are rejected.

| Switch | Collectors |
| --- | --- |
| `pod_logs` | `alloy-node` (logs), `alloy-events`, `alloy-receiver` (logs) |
| `pod_metrics` | `alloy-node` (metrics), `alloy-cluster`, `alloy-receiver` (metrics), the `ClusterNetworkPolicy` |
| Either | `alloy-receiver` (traces) |

#### Trusted labels

Alloy applies the labels Grafana access depends on in a final stage for every
log line and metric:

- `cluster` and `k8s_cluster_name` from the workspace.
- `is_alloy`: `"true"` for Alloy's own telemetry and anything in the
  `grafana-alloy` namespace, including the init container, otherwise `"false"`.
  Do not move a collector to a workload namespace.

Before that, it removes any supplied `cluster`, `k8s_cluster_name`,
`is_alloy`, `business_unit`, `product`, `environment`, `is_production` and
`owner`, including `exported_*` copies, and `service_name` from metrics:

- `namespace` comes from discovery for pod logs and annotation jobs, which set
  it as a target label so `honor_labels=false` renames application copies. It
  comes from trusted platform output for KSM, kubelet and cAdvisor, and from
  the matched pod for OTLP. Kubelet, cAdvisor machine, resource, API server
  (`default`) and cluster-scoped KSM series are node or cluster data.
  `exported_namespace` is always dropped. Pod annotations cannot add log
  labels or replace the namespace.
- Kubernetes only requires an Event's involved object to be in the Event's own
  namespace when the Event has no `action`. Anyone who can create
  `events.k8s.io` Events, including the `edit` role, could otherwise name
  another namespace. Events with an `action`, such as scheduler events, are
  therefore namespace-less (engineers only) and keep the claimed namespace as
  untrusted `object_namespace` structured metadata.
- Namespace labels `container-platform/{bu,product,environment,is-production,owner}`
  provide `business_unit`, `product`, `environment`, `is_production` and
  `owner`. Data is matched to the immutable `kubernetes.io/metadata.name`
  label on namespaces listed from the API once a minute, so scaled-to-zero
  namespaces still match. Unmatched or namespace-less data is kept without
  tenant labels, never dropped.
- Pod logs keep `pod`, `node`, `controller_kind`, `controller` and
  `service_instance_id` as Loki structured metadata, not index labels.
  `service_name` is for display only.

Traces carry the same values as resource attributes, set in the receiver's
final stage: `cluster`, `k8s.cluster.name`, `namespace`, `pod` and `is_alloy`.
They have no tenant attributes. [Tempo team rules](../observability-platform/docs/grafana-cloud/overview.md#production-loki-mimir-and-tempo-visibility)
cannot require cluster, namespace and marker together. Neither reader team
gets Query on Tempo, even for its own pods.

Neither log contents, pod labels, annotations, OTLP attributes nor application
labels confer access. Job labels can be chosen by applications, so do not use
`job` for access.

#### Cost

Grafana Cloud bills by active series and log volume. cAdvisor and the API
server's histograms dominate; with every kubelet, cAdvisor, API server, KSM,
node-exporter and Alloy metric, expect active series to be several times the
previous KSM-only pilot and to grow with nodes, containers and API resources.
Overlay filesystems add an estimated 18 active series per `container_fs_*`
metric on the current three-node OCTO non-live cluster. This increase scales
with the number of containers.
Annotated applications, Envoy and OTLP add their own; traces are billed by
ingested volume. Review usage in OP after
activation. Adaptive Metrics can later aggregate or drop unused series without
changing collection, and the chart's default allow lists can be re-enabled per
source. Collectors request 850m CPU and 1.9Gi memory in total on one node, plus
100m and 256Mi for each additional node.

#### Before enabling either signal

1. Leave **both off** through the [OP production bootstrap](../observability-platform/docs/grafana-cloud/overview.md#octo-alloy-first-issuance).
   OP must confirm the writer and both readers are current and complete the
   [mandatory Grafana access checks](../observability-platform/docs/grafana-cloud/overview.md#pre-collection-access-checks)
   for **Loki, Mimir and Tempo** using controlled, non-sensitive canaries
   before any cluster data flows. Check that `grafanacloud-traces` and all
   other Tempo sources are Admin-only for users and review Grafana app grants.
   No evidence or any unexpected access means **stop**.
2. Confirm the Kubernetes context and check the tenant metadata with
   `kubectl get ns jake-hello-world-dev jake-hello-world-staging --show-labels`.
   Expect `octo`, `jake-hello-world`, `dev`/`staging`, `false`, `cloud-platform`
   respectively. Check the dedicated Alloy namespace is reserved for these collectors.
   Check that the [OP rules requiring `is_alloy`](../observability-platform/docs/grafana-cloud/overview.md#pre-collection-access-checks)
   are applied: until Alloy stamps the marker, non-OP users see no CP3 data.
3. Run the following from an OCTO non-live **pod on Alloy's network path**.
   Expect private addresses in `10.20.240.0/20` and valid TLS for all four,
   with HTTP 200 from Mimir and Loki. The Tempo and OTLP gateway endpoints
   come from the same hub ([`vpc-endpoints-grafana-ingest.tf`](https://github.com/ministryofjustice/modernisation-platform/blob/main/terraform/environments/core-network-services/vpc-endpoints-grafana-ingest.tf)).
   Alloy writes traces only through the OTLP gateway. The centralised-endpoints
   Route 53 Profile association and node route tables do not prove pod
   connectivity. Stop on public resolution or a TLS failure.

   ```sh
   for host in mimir-prod-55-cortex-gw.eu-west-2.vpce.grafana.net loki-prod-035-cortex-gw.eu-west-2.vpce.grafana.net \
     tempo-prod-25-cortex-gw.eu-west-2.vpce.grafana.net prod-gb-south-1-otlp-gateway.eu-west-2.vpce.grafana.net; do
     getent ahostsv4 "$host"
     curl -sS -o /dev/null -w '%{http_code}\n' "https://$host/"
   done
   ```

4. In a separate reviewed change set `access_verification` to the OP-approved
   evidence URL (GitHub issue or PR in `ministryofjustice/observability-platform`
   or `ministryofjustice/modernisation-platform-environments`, optionally an
   `#issuecomment-<number>`). Terraform checks the URL format, not the evidence:
   reviewers must confirm the checks cover all three signals and still apply.
   Enable `pod_logs`, `pod_metrics` or both, and apply `cluster-components`.
   Changes are expected only in OCTO non-live.

#### After activation

Check each collector's rollout (`kubectl -n grafana-alloy get daemonset,statefulset,deployment`),
repeat the pod network checks and monitor API load, collector memory, dropped
entries, write errors and ingestion volume. Pod Identity loads the writer and
the two user IDs from the secret and its tags into memory-backed storage at
pod start. Do not print the token. Check the enabled signals as OP in Explore:

```logql
{cluster="container-platform-octo-nonlive",namespace=~".+"}
{cluster="container-platform-octo-nonlive",job="integrations/kubernetes/eventhandler"}
```

```promql
count by (cluster, namespace, business_unit, product, environment, is_production, owner) (kube_pod_status_phase{cluster="container-platform-octo-nonlive"} == 1)
```

On `cp3-metrics`, start with active series by job and family and compare with
OP's usage view over time. Run the following expressions individually:

```promql
count by (job) ({cluster="container-platform-octo-nonlive"})
topk(20, count by (__name__) ({cluster="container-platform-octo-nonlive"}))
up{cluster="container-platform-octo-nonlive"} == 0
sum by (namespace, pod) (rate(container_cpu_usage_seconds_total{cluster="container-platform-octo-nonlive",container!=""}[5m]))
container_fs_usage_bytes{cluster="container-platform-octo-nonlive",job="integrations/kubernetes/cadvisor",container!="",device=~"overlay.+"}
kubelet_volume_stats_used_bytes{cluster="container-platform-octo-nonlive"}
sum by (verb, code) (rate(apiserver_request_total{cluster="container-platform-octo-nonlive"}[5m]))
node_load1{cluster="container-platform-octo-nonlive"}
count by (is_alloy) ({cluster="container-platform-octo-nonlive"})
```

Expect `up` to be 1 for every job and node. Auto Mode pods and nodes share the
EKS cluster security group, whose self-referencing rule should admit Alloy to
kubelets on port 10250. If a kubelet certificate does not verify, scrapes fail
closed (`up=0`, x509 errors). Do **not** fall back to `nodes/proxy` or
`insecure_skip_verify`: the token would then go to an unverified endpoint.
Check that cluster-scoped KSM series have no namespace or tenant labels, that
an empty Deployment's namespace has its metadata and that everything from
`grafana-alloy` is `is_alloy="true"`. Check the Kubernetes Monitoring app in
Grafana Cloud recognises the cluster. When an application sends traces, check
as an OP Admin on `grafanacloud-traces` that
`{ resource.cluster="container-platform-octo-nonlive" } | count() > 0` finds
them with the sending pod's `resource.namespace` and `resource.is_alloy`.

Compare with pods and namespace metadata, including both Jake namespaces,
system and monitoring. Verify `is_alloy` and repeat the access checks. For
unexpected visibility, stop ingestion and restrict the affected source
immediately: stopping collection does not remove historical logs or traces. To
stop traces alone, OP removes `traces:write`. To roll back, set both switches to
`false`, clear `access_verification` and apply CP3.
Contact OP for 401/403 responses or immediate revocation on suspected exposure.
All three tokens expire after 30 days even if collection stays off. Rotation is
separate follow-up work, not provided by the PDC rotator.

#### Local tests

From this directory, with Terraform, OpenSSL, network access to
`grafana.github.io` and Alloy 1.23.0 on `PATH`:

```sh
terraform -chdir=cluster-components init -backend=false
python3 cluster-components/tests/run_alloy_plan_tests.py
python3 cluster-components/tests/run_alloy_tests.py
```

Delete the generated `.terraform.lock.hcl` afterwards. Both tests use the
real Helm provider to render `k8s-monitoring`, then render the pinned `alloy`
chart in a second plan using each release's generated values. The tests do
not install anything or contact a cluster.

- `run_alloy_plan_tests.py` checks the activation gate in every workspace and
  each switch combination, the resources created, each rendered ClusterRole's
  exact grants and ServiceAccount binding, the Service, NetworkPolicy and
  controller settings, the rendered cAdvisor device filters and the
  `ClusterNetworkPolicy` selectors and single named port.
- `run_alloy_tests.py` runs every planned collector with real Alloy against
  local endpoints: synthetic kubelet and API server endpoints behind a test
  CA, KSM, node-exporter, annotated pods and services, a fake Kubernetes API
  for events, namespaces and pod lookups, OTLP clients and a local OTLP/HTTP
  sink for traces. It checks the exact labels and `is_alloy` for every job,
  log and event, the exact resource, span and event attributes of traces,
  spoofed labels and attributes, tenant Service exclusion, HTTP and HTTPS
  redirects, explicit port deduplication, job precedence, unlabelled
  monitoring targets, node-local scraping, that an untrusted
  kubelet certificate and applications never receive the token, the OTLP
  gateway credentials, and that OTLP from an unknown pod, including traces, is
  dropped.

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
