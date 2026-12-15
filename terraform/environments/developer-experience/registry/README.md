# Artifactory proof of concept

This opt-in production-account proof of concept uses the JFrog Platform chart
with one Artifactory pod, one PostgreSQL pod with persistent storage, and an
encrypted, versioned S3 filestore accessed through a namespace-scoped IAM role. Xray,
RabbitMQ, Distribution and the chart's nginx are disabled. The Cloud Platform
ingress can serve `registry.engineering.justice.gov.uk` over HTTPS after it is
explicitly enabled.

Bootstrap, release and ingress are disabled. No namespace, token, secrets or
service are provisioned by this component while they remain disabled.

Before enabling it:

1. In [cloud-platform-environments](https://github.com/ministryofjustice/cloud-platform-environments),
   create `namespaces/live.cloud-platform.service.justice.gov.uk/registry-prod`
   following `github-sts-prod`: production namespace metadata and team RBAC,
   resource limits and quota, ingress network policies, and namespace Terraform
   provider/backend configuration. Size the quota and storage for the chart.
   Add a `terraform-deployer` service account using the Cloud Platform
   service-account module, including token rotation. Add a `registry-eso`
   service account with the `registry-cloud-platform-eso` role, a Secrets
   Manager SecretStore, and ExternalSecrets to extract
   `registry/artifactory-keys` and `registry/artifactory-database` into
   Kubernetes secrets named `artifactory-keys` and `artifactory-database`,
   respectively, as in `github-sts-prod`. Its deployer's default role does
   **not** permit `statefulsets` or `serviceaccounts`: explicitly grant the
   deployer namespaced get, list, watch, create, update, patch and delete
   permissions for the rendered chart's statefulsets, serviceaccounts, secrets,
   configmaps, services, ingresses, network policies and pod disruption
   budgets. It also needs to read pods, persistent volume claims and events to
   track readiness. Helm stores its release records as secrets in the namespace;
   verify these permissions against the rendered chart and any upgrade hooks.
2. The Helm Kubernetes provider uses the production account's
   `cloud-platform/live-1` secret for the cluster endpoint, CA and OIDC issuer;
   the corresponding AWS OIDC provider must exist in that account. Once the
   namespace and deployer are ready, enable only `registry_bootstrap_enabled`
   in `registry.tf` by changing `local.is-production && false` to
   `local.is-production` in a reviewed change. This creates a KMS key and
   `registry/cloud-platform-service-account` Secrets Manager secret using the
   same modules as GitHub STS; it also creates the two application secrets and
   the scoped External Secrets IAM role, but does not deploy Artifactory.
   Replace the `CHANGEME` token value with the `terraform-deployer` token
   securely. Rotate and
   update it together with the Cloud Platform token. Keep bootstrap enabled:
   disabling it later plans to destroy the key and secret. The token and
   cluster connection details are read into Terraform state; protect access to
   that state.
3. Replace every `CHANGEME` value in the JSON Secrets Manager secrets:
   `registry/artifactory-keys` requires `master-key` and `join-key` (unique,
   persistent 64-character hexadecimal values), and
   `registry/artifactory-database` requires `postgres-password` and
   `artifactory-password` (unique alphanumeric values). Verify that External
   Secrets has synchronised both Kubernetes secrets before deploying.
   Back up these secrets securely; losing the master key can make encrypted data
   unrecoverable. Do not rotate database passwords by only changing the secret:
   the database and application credentials must be changed together.
4. Confirm the JFrog licence and image access with the vendor, the Cloud
   Platform storage class, resource quota and chart compatibility. Only then,
   enable by changing `registry_enabled` in `registry.tf` from
   `local.is-production && false` to `local.is-production` in a reviewed
   change. Disabling it later plans to destroy the release and its
   infrastructure.
5. Before exposing the service, securely initialise Artifactory and change its
   default administrator credentials using a private connection. In
   cloud-platform-environments, provision a cert-manager certificate for
   `registry.engineering.justice.gov.uk` with secret name `registry-prod-tls`,
   and arrange DNS: create a Cloud Platform Route 53 zone for that name,
   delegate it from the `engineering.justice.gov.uk` zone in the
   `developer-experience/dns` production component, and verify external-dns
   can manage it and certificate issuance succeeds. Then change
   `registry_ingress_enabled` in `registry.tf` to `true` in a reviewed change.

Despite the production account and namespace names, this is not production-ready:
the single Artifactory and PostgreSQL pods have no high availability, the
database has no automated backup, and the PostgreSQL connection is not TLS
protected. The production account and public DNS increase the impact of
misconfiguration or accidental data loss. Do not store sensitive or
irreplaceable artefacts until backup and restore, monitoring, access controls
and data protection have been agreed. A managed database would require verified
network connectivity between Cloud Platform and the Modernisation Platform VPC.
