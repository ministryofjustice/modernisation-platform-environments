# Grafana Cloud Git Sync

`grafana-cloud-git-sync.tf` configures Git Sync in the existing Observability
Platform Terraform root and state. It uses Grafana provider 4.57.0 without
changing dependencies, workflows, Amazon Managed Grafana or the existing
`grafana.cloud` and `grafana.stack` providers.

| Workspace | Stack | Repository branch | Git path |
| --- | --- | --- | --- |
| `observability-platform-development` | `mojobservabilitydevelopment` | `main` | `development/` |
| `observability-platform-production` | `mojobservabilityproduction` | `main` | `production/` |

Both use the internal repository
[`ministryofjustice/observability-platform-dashboards`](https://github.com/ministryofjustice/observability-platform-dashboards).
There is no long-lived development branch.

## Safe defaults and scope

The `grafana_cloud_git_sync` map defaults to empty. An environment absent from
the map creates no Git Sync resources and performs no Git Sync secret lookup.
Development can be opted in without enabling production.

An opt-in creates a GitHub App connection and a repository configuration.
`sync_enabled` defaults to `false`, so automatic dashboard reconciliation is
off during setup. `target = "folder"` confines provisioned resources to a new
Git Sync-managed folder, rather than the whole stack or existing tenant folders.
`workflows = []` makes the repository read-only from Grafana. There are no
export, migration, initial sync jobs, webhook configuration or dashboard
resources in this change. Existing live dashboards are not adopted or moved.

Keep protected `main` and review changes in the dashboards repository through
PRs. Do not grant the App a branch protection bypass. Grafana-side editing is
not enabled here; any future change must use only the `branch` workflow (PRs),
never `write` (direct commits). Automatic sync, once explicitly enabled, reads
the environment's Git path and reconciles its managed folder, including
deletions; review repository contents and UIDs before enabling it.

Both Terraform resources have `prevent_destroy`. Removing an opt-in after
deployment is not a safe way to pause sync: set `sync_enabled = false`.
Retiring a repository or its connection requires a separate reviewed change
and an assessment of Grafana's repository/folder cleanup behaviour.

## Prerequisites, completed out of band

1. Bootstrap `development/` and `production/` on protected `main` in the
   dashboards repository through its normal PR process. Neither directory
   exists at tree `553a7bf257bd2267aa559d694ddf33c18b557e89`. Git does not track
   empty directories; use a non-dashboard marker such as `.gitkeep`. Do not
   export existing Grafana dashboards as part of this setup. Later dashboard
   additions must have unique UIDs that do not collide with live resources.
2. Verify that the existing GitHub App installation includes this repository
   and has Grafana's required repository permissions: Administration read,
   Contents read/write, Metadata read, Pull requests read/write and Webhooks
   read/write. The connection requires only App ID, installation ID and private
   PEM. It does not use an OAuth client secret or a personal access token.
   The unrelated GitHub data source's App/installation is not assumed suitable
   and its secret lookups are not reused.
3. Create a dedicated service account and expiring token **inside each intended
   Grafana stack**, with Admin access for managing both connections and
   repositories. Official Terraform setup guidance permits Admin or the
   `Provisioning:Repositories` writer role; verify connection permissions too
   before using a narrower role. Verify token ownership, permissions and
   availability of `/apis/provisioning.grafana.app/v0alpha1/namespaces/stacks-<stack-id>/connections`
   and `/repositories` with an authorised administrator before opting in.
   Do not use the Cloud account access-policy token, an AMG token, or the
   existing Terraform-created stack token. The latter's `key` is already
   persisted by its token resource and would not meet this secret requirement.
4. In each environment's AWS account, create and populate these Secrets Manager
   secrets in `eu-west-2`, following the existing `grafana-cloud/...` naming
   convention. Supply values using an approved secure UI or credential
   provisioning process, not chat, Git, CLI literals or Terraform variables.

| Default secret identifier | Value format |
| --- | --- |
| `grafana-cloud/git-sync/github-app-private-key` | Raw multiline private PEM, not JSON or base64 |
| `grafana-cloud/git-sync/stack-api-token` | Raw stack service-account token, not JSON |

Terraform reads `AWSCURRENT` with the workspace AWS provider. Its execution role
needs `secretsmanager:GetSecretValue` on these secrets and `kms:Decrypt` if an
approved customer-managed key is used. Keep access limited to authorised
operators and the Terraform execution role; verify existing role permissions
before rollout. Secret metadata and values are populated out of band; this
configuration does not create placeholder values or take ownership of token
issuance. The non-secret identifiers can be overridden to reference approved
existing secrets. Do not reference the data source credentials merely because
they already exist.

Actual stack permissions, App installation access and secret availability
cannot be verified by credential-free local tests. These remain rollout gates.
This PR does not change the App installation, external Grafana resources or
Secrets Manager values.

## Credential handling and rotation

The AWS `aws_secretsmanager_secret_version` **ephemeral resource** is used,
not the normal data source. The PEM is base64-encoded in memory and passed only
to the provider's write-only `secure.private_key.create` map. The stack token
is passed only to the dedicated `grafana.git-sync` provider's `auth`, alongside
the stack URL and `stack_id`. Neither new credential is an output or a
Terraform-managed token resource. Terraform does not persist these values in
state or saved plans. This does not remove historical credentials stored by
unrelated existing resources/data sources: continue to restrict backend and
plan access.

Write-only arguments require Terraform **1.11 or later**; production CI used
1.17.3 for the prerequisite upgrade. Do not use 1.10 for this configuration.
Do not enable Terraform/provider debug logging with real credentials.
Saved-plan apply reopens the ephemeral lookups, so credentials must remain
available during both plan and apply.

For PEM rotation, populate a new `AWSCURRENT` version out of band and increment
the non-secret `private_key_version` in a reviewed change. The provider cannot
detect changes to write-only values without `secure_version` changing.
Rotate the stack token out of band before expiry; it is read afresh for every
operation and does not use `private_key_version`.

## Staged rollout

After the development prerequisites are met, add only development's non-secret
configuration to a reviewed `.auto.tfvars` file in this root or supply the map
through the approved Terraform input mechanism. For example (IDs are illustrative):

```hcl
grafana_cloud_git_sync = {
  development = {
    app_id          = "12345"
    installation_id = "67890"
    # sync_enabled remains false during initial setup.
  }
}
```

Review a development plan: only the new connection and repository should be
added for Git Sync, with no replacements of existing resources. Keep the
workflow's gated development apply unapproved until an authorised operator
has reviewed prerequisites and the plan. After an authorised deployment,
check connection/repository health, the folder target, `main`, `development/`,
read-only workflows and disabled automatic sync in Grafana. Do not invoke
export/migration, sync, delete or orphan-cleanup jobs during initial setup.

Enable `sync_enabled = true` only in a subsequent reviewed rollout after
checking dashboard contents and UIDs. Validate development before adding a
separate `production` entry with its own stack token and `production/` path.
No deployment approval or apply is performed by this PR.

## Credential-free local checks

```sh
terraform -chdir=terraform/environments/observability-platform init -backend=false
terraform -chdir=terraform/environments/observability-platform validate
python3 terraform/environments/observability-platform/tests/run_git_sync_tests.py
```

The targeted harness uses copies of the real Git Sync configuration in
disposable local roots, synthetic credentials and local API stubs. It checks
environment opt-in, paths, safe defaults, provider namespace/auth wiring and
absence of credential values from saved plans and local state. It does not
prove live Grafana/GitHub compatibility or authorise any deployment.

## References

- [Official Grafana Cloud Terraform Git Sync setup](https://grafana.com/docs/grafana-cloud/learn-and-build/as-code/git-sync/git-sync-setup/set-up-terraform/)
- [Connection schema at provider 4.57.0](https://github.com/grafana/terraform-provider-grafana/blob/v4.57.0/docs/resources/apps_provisioning_connection_v0alpha1.md)
- [Repository schema at provider 4.57.0](https://github.com/grafana/terraform-provider-grafana/blob/v4.57.0/docs/resources/apps_provisioning_repository_v0alpha1.md)
- [AWS ephemeral secret lookup at provider 6.75.0](https://github.com/hashicorp/terraform-provider-aws/blob/v6.75.0/website/docs/ephemeral-resources/secretsmanager_secret_version.html.markdown)
- [Git Sync prerequisites and GitHub App permissions](https://grafana.com/docs/grafana-cloud/learn-and-build/as-code/git-sync/git-sync-setup/set-up-before/)
