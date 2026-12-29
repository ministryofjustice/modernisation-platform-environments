# Observability Platform

This environment runs the Observability Platform's central Grafana estate on
the Modernisation Platform. It manages the Amazon Managed Grafana (AMG)
workspace and the Grafana Cloud stack, and connects them to tenant AWS
accounts. See the
[user guide](https://user-guide.observability-platform.service.justice.gov.uk/)
for tenant documentation.

It is owned by `@ministryofjustice/observability-platform` (see `CODEOWNERS`).
Development alerts go to `#observability-platform-development-alerts` and
production alerts to `#observability-platform-production-alerts`.

## Environments

| | Development | Production |
| --- | --- | --- |
| AMG Grafana version | 12.4 | 10.4 |
| AMG API key rotator | 1.2.3 (service account tokens) | 1.0.10 (legacy API keys) |
| Grafana Cloud stack | `mojobservabilitydevelopment` | `mojobservabilityproduction` |

## Amazon Managed Grafana

| File | Contents |
| --- | --- |
| `amg-tenant-environment-configurations.tf` | Tenants, their AWS accounts and data source flags. The header comment lists the flag defaults. |
| `amg-tenants.tf` | Tenant lookups and the tenant-configuration module call. |
| `amg-workspace.tf` | The workspace, its SSO roles, the default Prometheus and GitHub data sources, the remote CloudWatch IAM policy and the Amazon Managed Service for Prometheus workspace. |
| `amg-dashboards.tf` | Dashboards loaded from [`dashboards/`](dashboards/README.md). |
| `amg-api-key-rotator.tf` | The API key rotator Lambda and its weekly schedule. |

If rotation fails, follow
[API key rotation recovery](docs/amazon-managed-grafana/api-key-rotation-recovery.md).

## Grafana Cloud

| File | Contents |
| --- | --- |
| `grafana-cloud-tenant-environment-configurations.tf` | Grafana Cloud tenants and their AWS accounts. |
| `grafana-cloud-stack.tf` | The stack, and the Terraform service account and token used by its providers. |
| `grafana-cloud-sso.tf` | GitHub SSO, tenant teams and folders, and platform team query access. |
| `grafana-cloud-data-sources.tf` | GitHub and per-account AWS data sources. |
| `grafana-cloud-cloudwatch.tf` | Pilot CloudWatch role for the Observability Platform account. |
| `grafana-cloud-cp3-ingest.tf` | Production write policy, rotating token and encrypted secret for the [OCTO non-live Alloy pilot](../cloud-platform/README.md#octo-non-live-grafana-alloy-pilot). |
| `grafana-cloud-cp3-access.tf` | Production GitHub team sync and label-based access control (LBAC) on `cp3-logs` and `cp3-metrics`. All Tempo sources are Admin-only for users. Review [source dependencies](docs/grafana-cloud/overview.md#before-approving-production-access-changes) before approval. |
| `grafana-cloud-cp3-readers.tf` | Rotating Loki and Mimir reader tokens and password checks. Follow the [pre-collection checks](docs/grafana-cloud/overview.md#pre-collection-access-checks) before enabling either signal. |
| `grafana-cloud-git-sync.tf` | Git Sync of dashboards. |
| `grafana-cloud-pdc-*.tf` | Private Data Source Connect networks, guarded migration, signing tokens and rolling agent refresh. |
| `grafana-cloud-token-rotation.tf` | Common 60-day lifetime and 30-day renewal window for CP3 and PDC. |

Documentation:

- [Grafana Cloud overview](docs/grafana-cloud/overview.md): deployment order,
  credential prerequisites and data sources.
- [Git Sync](docs/grafana-cloud/git-sync.md).
- [CP3 token rotation runbook](docs/grafana-cloud/cp3-token-rotation.md):
  first cutover, manual workflow fallback, Alloy pod recreation and rollback.
- [PDC token rotation runbook](docs/grafana-cloud/pdc-token-rotation.md):
  **required before the first plan**: freeze enrolment, reconcile the journal
  and disable external schedules. Also covers onboarding, monitoring and rollback.

## Other resources

- `securityhub-metrics.tf` and `lambda/securityhub_metrics/`: a central event bus
  and a Lambda that publishes new high and critical Security Hub findings as
  CloudWatch metrics.
- `observability-platform.tf`: the observability-platform-tenant module for
  this account.
- `secrets-manager.tf` and `data.tf`: secret containers and lookups. CP3 writer
  versions are managed separately in `grafana-cloud-cp3-ingest.tf`.
- `contrib/`: operational scripts:
  - `delete-contact-point.sh`: removes an AMG contact point from the
    notification policy tree, then deletes it.
  - `refresh-pdc-agents.py`: ECS rolling refresh and deployment checks only.
    Terraform issues and publishes tokens; the helper never receives them.

Identity Centre groups are resolved by display name using `ListGroups`, as the
read-only SSO role does not permit the alternative `GetGroupId` lookup.

## Tests

The `observability-platform` workflow runs these tests on every pull request
and push to `main` that changes this environment. They need Terraform and
Python 3, and no AWS credentials.

```bash
cd terraform/environments/observability-platform
python3 -u tests/run_amg_prometheus_tests.py
python3 -u tests/run_git_sync_tests.py
python3 -u tests/run_pdc_rotation_tests.py

for module in modules/grafana-cloud/{account-ownership,aws-account-data-sources,tenant-configuration}; do
  terraform -chdir="${module}" init -backend=false && terraform -chdir="${module}" test
done
```

The same workflow plans both environments on pull requests. A branch can
apply development after approval; production applies from `main`. Tests use
disposable local state and mocks. The PDC tests also use real provider diffs
and a loopback Secrets Manager endpoint, not AWS or Grafana accounts.

### Local CP3 rotation and access checks

Before changing CP3 tokens or Grafana access, run these checks locally
from `terraform/environments/observability-platform`. They do not run in CI.
Initialise the provider cache once. The tests use disposable local state,
synthetic credentials, a loopback Secrets Manager stub and mock providers.
Refresh-free plans exercise the real providers' cutover and renewal decisions.

```bash
terraform init -backend=false
python3 -u tests/run_cp3_ingest_tests.py
python3 -u tests/run_cp3_access_tests.py
```
