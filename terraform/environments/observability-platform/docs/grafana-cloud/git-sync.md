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

## What is created

- Three Secrets Manager containers (metadata only, no values or versions) in
  each account, in `secrets-manager.tf`. The PEM container was added by #21089.
- Once all three secrets have a current value: a GitHub App connection and a
  repository configuration in that environment's stack.

The repository has automatic sync **enabled** (every 300 seconds) with
`target = "folder"`, so provisioned dashboards are confined to a new Git
Sync-managed folder rather than the whole stack or existing tenant folders.
`workflows = []` makes the repository read-only from Grafana: dashboard changes are made through
PRs to protected `main` in the dashboards repository. Do not grant the App a
branch protection bypass; any future Grafana-side editing must use only the
`branch` workflow (PRs), never `write`.

Sync reconciles the managed folder with the environment's Git path, including
deletions. There are no export or migration jobs, webhook configuration or
dashboard resources in this change, and existing live dashboards are not
adopted or moved. Dashboards added to the repository must have UIDs that do
not collide with live resources.

Both Grafana resources have `prevent_destroy`. Removing a secret value after
deployment therefore fails the plan rather than deleting Git Sync; retiring it
requires a separate reviewed change.

## Rollout order

1. **Deploy the containers.** The PEM container already exists in both
   accounts (#21089). Merging this change creates the two empty ID containers
   and deletes the unused `grafana-cloud/git-sync/stack-api-token` container
   from #21089 (scheduled deletion with the default 30-day recovery window).
   If a token was stored there, revoke it in Grafana. Until all three secrets
   have values, Terraform reads no secret values and creates no Git Sync
   resources, so both environments plan and apply normally. If either ID
   secret name already exists in an account, import it into the matching
   `aws_secretsmanager_secret` resource instead of creating a duplicate.
2. **Prepare the dashboards repository.** Add `development/` and `production/`
   on protected `main` through its normal PR process (use a marker such as
   `.gitkeep`; Git does not track empty directories). Neither exists at tree
   `553a7bf257bd2267aa559d694ddf33c18b557e89`. Without its path, sync reports
   an error for that environment.
3. **Check the GitHub App.** Its installation must include the dashboards
   repository with Administration read, Contents read/write, Metadata read,
   Pull requests read/write and Webhooks read/write. This is not assumed to be
   the GitHub data source's App.
4. **Populate the secrets** in the AWS console (Secrets Manager, `eu-west-2`,
   Plaintext tab), development first. Do not share values in chat, Git, CLI
   literals or Terraform variables.

   | Secret | Value |
   | --- | --- |
   | `grafana-cloud/git-sync/github-app-id` | Numeric App ID |
   | `grafana-cloud/git-sync/github-app-installation-id` | Numeric installation ID |
   | `grafana-cloud/git-sync/github-app-private-key` | Raw multiline private PEM, not JSON or base64 |

5. **Deploy.** The next plan for that environment adds only the connection and
   repository. Populating production's secrets later rolls it out separately.
   Afterwards, check connection and repository health, the folder target,
   `main` and the environment's path in Grafana.

## Authentication and credential handling

The `grafana.git-sync` provider reuses the existing Terraform-managed `terraform`
stack service account token (`grafana_cloud_stack_service_account_token.terraform`,
basic role Admin), adding `stack_id` for the provisioning API namespace. That
token's key is already stored in Terraform state by its resource; this change
does not add or remove that exposure. Official Terraform guidance permits Admin
for connections and repositories, but the token's live access to
`/apis/provisioning.grafana.app/v0alpha1/namespaces/stacks-<stack-id>/connections`
and `/repositories` has not been verified and is a rollout check.

Terraform only lists the three secrets and their version metadata (not values)
to decide whether Git Sync is ready. When it is, the App ID and installation ID
are read with the normal data source; they are not secret and are stored in
state as connection attributes. The PEM is read with the AWS
`aws_secretsmanager_secret_version` **ephemeral resource**, base64-encoded in
memory and passed only to the write-only `secure.private_key.create` argument,
so it is not persisted in state or saved plans. Write-only arguments require
Terraform **1.11 or later**. Saved-plan apply reopens the ephemeral lookup, so
the PEM must remain available during plan and apply. Do not enable
Terraform/provider debug logging with real credentials.

The Terraform execution role needs `secretsmanager:ListSecrets`,
`ListSecretVersionIds` and `GetSecretValue` on these secrets; verify existing
role permissions before rollout.

**PEM rotation:** store a new value in the AWS console. `secure_version` is
derived from the creation time of the current PEM version, so the next deploy
resends the new key automatically.

## Credential-free local checks

```sh
terraform -chdir=terraform/environments/observability-platform init -backend=false
terraform -chdir=terraform/environments/observability-platform validate
python3 terraform/environments/observability-platform/tests/run_git_sync_tests.py
```

The harness runs copies of the real Git Sync file, provider and secret
containers in a disposable root against a local Secrets Manager stub with
synthetic values. It checks container-only bootstrap with no value reads,
no-op behaviour while secrets are empty or partially populated, both
environments' paths and settings, automatic PEM rotation, ID validation and
absence of the PEM from saved plans and mock state. It does not prove live
Grafana, GitHub or IAM compatibility.

## References

- [Official Grafana Cloud Terraform Git Sync setup](https://grafana.com/docs/grafana-cloud/learn-and-build/as-code/git-sync/git-sync-setup/set-up-terraform/)
- [Connection schema at provider 4.57.0](https://github.com/grafana/terraform-provider-grafana/blob/v4.57.0/docs/resources/apps_provisioning_connection_v0alpha1.md)
- [Repository schema at provider 4.57.0](https://github.com/grafana/terraform-provider-grafana/blob/v4.57.0/docs/resources/apps_provisioning_repository_v0alpha1.md)
- [AWS ephemeral secret lookup at provider 6.75.0](https://github.com/hashicorp/terraform-provider-aws/blob/v6.75.0/website/docs/ephemeral-resources/secretsmanager_secret_version.html.markdown)
