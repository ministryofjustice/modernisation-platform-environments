# Artifactory proof of concept

This opt-in development-only deployment uses the JFrog Platform chart with one
Artifactory pod, one PostgreSQL pod with persistent storage, and an encrypted,
versioned S3 filestore accessed through a namespace-scoped IAM role. Xray,
RabbitMQ, Distribution and the chart's nginx are disabled. The Cloud Platform
ingress can serve `registry.engineering.justice.gov.uk` over HTTPS after it is
explicitly enabled.

Before enabling it:

1. Provision the `registry-dev` Cloud Platform namespace, deploy service
   account and namespace permissions through Cloud Platform. Store its token as
   the plaintext value of the development account's
   `registry/cloud-platform-service-account` Secrets Manager secret. The
   existing `cloud-platform/live-1` secret must contain the cluster connection
   details and its OIDC provider must exist in the account.
2. Create Kubernetes secrets in the namespace out of band:
   `artifactory-keys` with `master-key` and `join-key` (unique, persistent
   64-character hexadecimal values), and `artifactory-database` with
   `postgres-password` and `artifactory-password` (unique alphanumeric values).
   Back up these secrets securely; losing the master key can make encrypted data
   unrecoverable. Do not rotate database passwords by only changing the secret:
   the database and application credentials must be changed together.
3. Confirm an appropriate Artifactory licence, Cloud Platform storage class,
   resource quota, and access to JFrog container images. Enable by changing
   `registry_enabled` in `registry.tf` from `local.is-development && false`
   to `local.is-development` in a reviewed change. The deploy token and
   cluster connection details are read into Terraform state. Disabling it later
   plans to destroy the release and its infrastructure.
4. Before exposing the service, securely initialise Artifactory and change its
   default administrator credentials using a private connection. Provision a
   cert-manager certificate for `registry.engineering.justice.gov.uk` in the
   namespace with secret name `registry-dev-tls`, and ensure external DNS is
   authorised to manage that name. Then change `registry_ingress_enabled` in
   `registry.tf` to `true` in a reviewed change.

This is not production-ready: the bundled database has no high availability or
automated backup configured, and the PostgreSQL connection is not TLS protected.
Plan backup and restore, monitoring and access controls before using real
artefacts. A managed database would require verified network
connectivity between Cloud Platform and the Modernisation Platform VPC.
