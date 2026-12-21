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
| `grafana-cloud-cp3-ingest.tf` | Production write policy, encrypted secret and [automatic first issuance](docs/grafana-cloud/overview.md#octo-alloy-first-issuance) for the [OCTO non-live Alloy pilot](../cloud-platform/README.md#octo-non-live-grafana-alloy-pilot). |
| `grafana-cloud-cp3-access.tf` | Production Loki, Tempo and customer Mimir permissions, GitHub team sync and label-based access control (LBAC) on `cp3-logs`, `cp3-metrics` and `cp3-traces`. Review [source dependencies](docs/grafana-cloud/overview.md#before-approving-production-access-changes) before approval. |
| `grafana-cloud-cp3-readers.tf` | Automatic first reader connections after permissions and LBAC checks. Follow the [pre-collection checks](docs/grafana-cloud/overview.md#pre-collection-access-checks) before enabling either signal. |
| `grafana-cloud-git-sync.tf` | Git Sync of dashboards. |
| `grafana-cloud-pdc-*.tf` | Private Data Source Connect networks, token rotation and the rotator Lambda. |

Documentation:

- [Grafana Cloud overview](docs/grafana-cloud/overview.md): deployment order,
  credential prerequisites and data sources.
- [Git Sync](docs/grafana-cloud/git-sync.md).
- [PDC token rotation runbook](docs/grafana-cloud/pdc-token-rotation.md):
  onboarding, monitoring, failure and rollback.

## Other resources

- `securityhub-metrics.tf` and `lambda/securityhub_metrics/`: a central event bus
  and a Lambda that publishes new high and critical Security Hub findings as
  CloudWatch metrics.
- `observability-platform.tf`: the observability-platform-tenant module for
  this account.
- `secrets-manager.tf` and `data.tf`: secret containers and lookups. Secret
  values are populated outside Terraform.
- `contrib/`: operational scripts:
  - `delete-contact-point.sh`: removes an AMG contact point from the
    notification policy tree, then deletes it.
  - `bootstrap-pdc-secret.py`: the PDC first-token bootstrap.
  - `bootstrap-cp3-grafana.py`: first issuance only for the OCTO Alloy writer and the production Loki and Mimir readers.
  - `check-pdc-readiness.sh`: read-only PDC readiness checks.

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

The same workflow plans both environments on pull requests and applies them
from `main`.

### Local CP3 bootstrap and access checks

Before changing a bootstrap or CP3 Grafana access, run these checks locally
from `terraform/environments/observability-platform`. They do not run in CI.
Initialise the provider cache once; the tests run offline using disposable
Terraform roots, mock providers and synthetic credentials.

```bash
terraform init -backend=false
python3 -u tests/run_cp3_ingest_tests.py
python3 -u tests/run_cp3_access_tests.py
```
