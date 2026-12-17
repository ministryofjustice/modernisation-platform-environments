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

- Four Secrets Manager containers (metadata only, no values or versions) in
  each account, in `secrets-manager.tf`. The signing key is separate from the
  existing GitHub App credentials.
- Once all three secrets have a current value: a GitHub App connection and a
  repository configuration in that environment's stack. SSH commit signing is
  configured in place once that environment has an approved signer configured
  and its signing secret has an `AWSCURRENT` value.

The repository has automatic sync **enabled** (every 300 seconds) with
`target = "folder"`, so provisioned dashboards are confined to a new Git
Sync-managed folder rather than the whole stack or existing tenant folders.
`workflows = ["branch"]` lets Grafana editors change Git Sync-managed
dashboards in Grafana: saving commits the change to a new branch in the
dashboards repository and opens a PR against protected `main`. Git remains
authoritative. The change reaches Grafana only after the PR is reviewed and
merged and the next sync runs. The `write` workflow (direct commits to `main`)
is deliberately not enabled, and the App must not be given a branch
protection bypass. Whether Grafana's commits satisfy `main`'s required
signatures and linear history must be confirmed in the smoke test below.

Only dashboards in the Git Sync-managed folder are saved to Git. Ordinary
dashboards elsewhere in the stack are not exported automatically, and this
change does not migrate existing dashboards.

Sync reconciles the managed folder with the environment's Git path, including
deletions. There are no export or migration jobs, webhook configuration or
dashboard resources in this change, and existing live dashboards are not
adopted or moved. Dashboards added to the repository must have UIDs that do
not collide with live resources.

Both Grafana resources have `prevent_destroy`. Removing a secret value after
deployment therefore fails the plan rather than deleting Git Sync; retiring it
requires a separate reviewed change.

## Rollout order

1. **Deploy the container.** The existing GitHub App secrets and Git Sync
   resources remain unchanged. For a new environment, Terraform creates an
   empty `grafana-cloud/git-sync/commit-signing-key` container.
   If a container already exists, import it into the matching
   `aws_secretsmanager_secret` resource instead of creating a duplicate.
2. **Dashboards repository paths.** `development/.gitkeep` and
   `production/.gitkeep` are on protected `main` (dashboards repository PR #2).
3. **Check the GitHub App.** Its installation must include the dashboards
   repository with Administration read, Contents read/write, Metadata read,
   Pull requests read/write and Webhooks read/write. Contents and Pull
   requests write are needed to push branches and open PRs. This is not
   assumed to be the GitHub data source's App.
4. **Check the existing App secrets** in the AWS console (Secrets Manager,
   `eu-west-2`, Plaintext tab). If bootstrapping Git Sync from scratch, populate
   these separately, development first. Do not share values in chat, Git, CLI
   literals or Terraform variables.

   | Secret | Value |
   | --- | --- |
   | `grafana-cloud/git-sync/github-app-id` | Numeric App ID |
   | `grafana-cloud/git-sync/github-app-installation-id` | Numeric installation ID |
   | `grafana-cloud/git-sync/github-app-private-key` | Raw multiline private PEM, not JSON or base64 |

5. **Check signing prerequisites in both accounts.** The signing configuration
   uses `MOJ Observability Platform Bot` and
   `157405319+moj-observability-platform-bot@users.noreply.github.com` for both
   stacks. Each account needs its own dedicated passphrase-free SSH signing
   key. Register each public key as an **SSH Signing Key** (not an authentication
   key) on `moj-observability-platform-bot`. Store each raw multiline private
   key (not JSON, base64, or the App PEM) as `AWSCURRENT` in that account's
   signing secret. When uploading or rotating a key, use a local file to
   preserve line breaks:

   ```sh
   aws secretsmanager put-secret-value \
     --region eu-west-2 \
     --secret-id grafana-cloud/git-sync/commit-signing-key \
     --secret-string file:///path/to/signing-key
   ```

   A configured signer without a current signing secret fails the plan rather
   than silently removing signing. The App's three-secret gate remains
   independent.
6. **Deploy the Terraform PR to development before merging it.** The
   `observability-platform` PR workflow plans both environments. Approve the
   `observability-platform-development` deployment when ready to apply to
   development; the PR does not apply to production. If the production plan
   fails or cannot find the current signing key, report the blocker and keep
   the PR unmerged; do not bypass the check.
7. **Development smoke test** before production:
   - In the development Git Sync folder, create one new dashboard, or edit one
     dashboard you explicitly chose to manage there, and save it. Grafana
     should offer only "save to a new branch / open PR", not a direct commit to
     `main`.
   - Confirm a branch and PR appear in the dashboards repository under
     `development/`, raised by the GitHub App, and that nothing was pushed
     directly to `main`.
   - Confirm the **new** commit is verified by GitHub and the PR meets `main`'s
     protection (required signed commits, linear history and reviews) without
     any bypass. The existing unsigned commit in
     [dashboards #3](https://github.com/ministryofjustice/observability-platform-dashboards/pull/3)
     cannot be fixed retroactively by this change. If the new commit is not
     accepted as signed, stop and resolve this before production; do not use
     the open [exception](https://github.com/ministryofjustice/developer-experience-github-management/pull/161).
   - Merge the dashboard PR through the normal review process and confirm the
     change syncs back into Grafana within about 300 seconds.
8. **Production rollout.** Only after GitHub shows the fresh development
   Grafana commit as **Verified**, the development smoke test succeeds, and
   the production plan passes, merge the Terraform PR. The `main` workflow
   deploys to production. Verify a fresh production PR without bypassing
   protection.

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

The signing key is read ephemerally and passed **raw**, without base64 encoding,
only to the write-only repository `secure.commit_signing_key.create` argument.
It is not persisted in Terraform state or saved plans. The repository's
`secure_version` derives from the current AWS version ID so a new current
version is resent. Keep the key available during both plan and apply. A
configured signer with no `AWSCURRENT` key fails the plan.

CI apply assumes `MemberInfrastructureAccess`. Its
[member bootstrap policy](https://github.com/ministryofjustice/modernisation-platform/blob/main/terraform/environments/bootstrap/member-bootstrap/iam.tf)
allows `secretsmanager:*` on `*`, covering the required `ListSecrets`,
`ListSecretVersionIds` and `GetSecretValue` calls. CI plan uses
`github-actions-plan`, whose AWS `ReadOnlyAccess` policy includes
`secretsmanager:List*`; its account-restricted bootstrap policy also grants
`GetSecretValue`. No new grant is needed by these definitions. Actual effective
permissions, including boundaries and explicit denies, have not been checked in
either account and must be confirmed during rollout.

**PEM rotation:** store a new value in the AWS console. `secure_version` is
derived from the creation time of the current PEM version, so the next deploy
resends the new key automatically.

**SSH signing key rotation:** register the new public signing key on the
approved identity first, then use the same CLI upload in the relevant account
to store its raw private key as a new `AWSCURRENT` version. The next deploy
updates the existing repository. Verify a fresh signed PR before retiring the
old public key. Rotate development and production separately.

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
SSH signing in both environments, including fail-closed plans without a
current signing key, rotation, and absence of either key from saved plans and
mock state. Provider schema and local checks do not prove that Grafana Cloud
signing, GitHub verification or effective IAM permissions work on these stacks.

## References

- [Official Grafana Cloud Terraform Git Sync setup](https://grafana.com/docs/grafana-cloud/learn-and-build/as-code/git-sync/git-sync-setup/set-up-terraform/)
- [Connection schema at provider 4.57.0](https://github.com/grafana/terraform-provider-grafana/blob/v4.57.0/docs/resources/apps_provisioning_connection_v0alpha1.md)
- [Repository schema at provider 4.57.0](https://github.com/grafana/terraform-provider-grafana/blob/v4.57.0/docs/resources/apps_provisioning_repository_v0alpha1.md)
- [AWS ephemeral secret lookup at provider 6.75.0](https://github.com/hashicorp/terraform-provider-aws/blob/v6.75.0/website/docs/ephemeral-resources/secretsmanager_secret_version.html.markdown)
