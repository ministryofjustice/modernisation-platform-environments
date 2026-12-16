# Git Sync is created automatically once every secret below has an AWSCURRENT value.
# Until then (including the first deploy, which creates the empty containers), nothing is read or created.
locals {
  grafana_cloud_git_sync_secrets = {
    app_id          = aws_secretsmanager_secret.grafana_cloud_git_sync_github_app_id
    installation_id = aws_secretsmanager_secret.grafana_cloud_git_sync_github_app_installation_id
    private_key     = aws_secretsmanager_secret.grafana_cloud_git_sync_private_key
  }

  # Literal names keep the gate known at plan time, before the containers exist.
  grafana_cloud_git_sync_secret_names = {
    app_id          = "grafana-cloud/git-sync/github-app-id"
    installation_id = "grafana-cloud/git-sync/github-app-installation-id"
    private_key     = "grafana-cloud/git-sync/github-app-private-key"
  }
}

data "aws_secretsmanager_secrets" "grafana_cloud_git_sync" {
  filter {
    name   = "name"
    values = values(local.grafana_cloud_git_sync_secret_names)
  }
}

# Version metadata only; no secret values are read here.
data "aws_secretsmanager_secret_versions" "grafana_cloud_git_sync" {
  for_each = {
    for key, name in local.grafana_cloud_git_sync_secret_names : key => name
    if contains(data.aws_secretsmanager_secrets.grafana_cloud_git_sync.names, name)
  }

  secret_id = each.value
}

locals {
  grafana_cloud_git_sync_current_versions = {
    for key, secret in data.aws_secretsmanager_secret_versions.grafana_cloud_git_sync :
    # An empty container returns null versions.
    key => one([for version in coalesce(secret.versions, []) : version if contains(version.version_stages, "AWSCURRENT")])
  }

  grafana_cloud_git_sync_enabled = contains(["development", "production"], local.environment) && alltrue([
    for key in keys(local.grafana_cloud_git_sync_secret_names) :
    lookup(local.grafana_cloud_git_sync_current_versions, key, null) != null
  ])
}

# App and installation IDs are not secret and are stored in state as connection attributes.
data "aws_secretsmanager_secret_version" "grafana_cloud_git_sync_github_app_id" {
  count = local.grafana_cloud_git_sync_enabled ? 1 : 0

  secret_id = local.grafana_cloud_git_sync_secrets.app_id.id
}

data "aws_secretsmanager_secret_version" "grafana_cloud_git_sync_github_app_installation_id" {
  count = local.grafana_cloud_git_sync_enabled ? 1 : 0

  secret_id = local.grafana_cloud_git_sync_secrets.installation_id.id
}

# The PEM is read ephemerally and only passed to a write-only argument, so it is kept out of plan and state.
ephemeral "aws_secretsmanager_secret_version" "grafana_cloud_git_sync_private_key" {
  count = local.grafana_cloud_git_sync_enabled ? 1 : 0

  secret_id = local.grafana_cloud_git_sync_secrets.private_key.id
}

locals {
  grafana_cloud_git_sync_app_id          = local.grafana_cloud_git_sync_enabled ? trimspace(data.aws_secretsmanager_secret_version.grafana_cloud_git_sync_github_app_id[0].secret_string) : null
  grafana_cloud_git_sync_installation_id = local.grafana_cloud_git_sync_enabled ? trimspace(data.aws_secretsmanager_secret_version.grafana_cloud_git_sync_github_app_installation_id[0].secret_string) : null
}

locals {
  grafana_cloud_git_sync_signers = {
    development = {
      name  = "MOJ Observability Platform Bot"
      email = "157405319+moj-observability-platform-bot@users.noreply.github.com"
    }
    production = {
      name  = "MOJ Observability Platform Bot"
      email = "157405319+moj-observability-platform-bot@users.noreply.github.com"
    }
  }
  grafana_cloud_git_sync_signer              = lookup(local.grafana_cloud_git_sync_signers, local.environment, null)
  grafana_cloud_git_sync_signing_secret_name = "grafana-cloud/git-sync/commit-signing-key"
}

data "aws_secretsmanager_secrets" "grafana_cloud_git_sync_signing" {
  filter {
    name   = "name"
    values = [local.grafana_cloud_git_sync_signing_secret_name]
  }
}

data "aws_secretsmanager_secret_versions" "grafana_cloud_git_sync_signing" {
  count = contains(data.aws_secretsmanager_secrets.grafana_cloud_git_sync_signing.names, local.grafana_cloud_git_sync_signing_secret_name) ? 1 : 0

  secret_id = local.grafana_cloud_git_sync_signing_secret_name
}

locals {
  grafana_cloud_git_sync_signing_current = length(data.aws_secretsmanager_secret_versions.grafana_cloud_git_sync_signing) == 0 ? null : one([
    for version in coalesce(data.aws_secretsmanager_secret_versions.grafana_cloud_git_sync_signing[0].versions, []) :
    version if contains(version.version_stages, "AWSCURRENT")
  ])
  grafana_cloud_git_sync_signing_ready = local.grafana_cloud_git_sync_enabled && local.grafana_cloud_git_sync_signer != null && local.grafana_cloud_git_sync_signing_current != null
}

ephemeral "aws_secretsmanager_secret_version" "grafana_cloud_git_sync_signing" {
  count = local.grafana_cloud_git_sync_signing_ready ? 1 : 0

  secret_id = aws_secretsmanager_secret.grafana_cloud_git_sync_commit_signing_key.id
}

resource "grafana_apps_provisioning_connection_v0alpha1" "git_sync" {
  provider = grafana.git-sync
  count    = local.grafana_cloud_git_sync_enabled ? 1 : 0

  metadata {
    uid = "observability-platform-dashboards-github"
  }

  spec {
    title       = "Observability Platform dashboards GitHub App"
    description = "GitHub App connection for ${local.environment} dashboard Git Sync"
    type        = "github"
    # Grafana canonicalises GitHub connection URLs to this installation URL.
    url = "https://github.com/settings/installations/${local.grafana_cloud_git_sync_installation_id}"

    github {
      app_id          = local.grafana_cloud_git_sync_app_id
      installation_id = local.grafana_cloud_git_sync_installation_id
    }
  }

  secure {
    private_key = {
      create = base64encode(ephemeral.aws_secretsmanager_secret_version.grafana_cloud_git_sync_private_key[0].secret_string)
    }
  }
  # Write-only values are only resent when this changes; a new AWSCURRENT PEM version advances it automatically.
  secure_version = parseint(formatdate("YYYYMMDDhhmmss", local.grafana_cloud_git_sync_current_versions.private_key.created_time), 10)

  lifecycle {
    prevent_destroy = true

    precondition {
      condition     = can(regex("^[1-9][0-9]*$", local.grafana_cloud_git_sync_app_id)) && can(regex("^[1-9][0-9]*$", local.grafana_cloud_git_sync_installation_id))
      error_message = "The Git Sync GitHub App ID and installation ID secrets must contain only numeric IDs."
    }
  }
}

resource "grafana_apps_provisioning_repository_v0alpha1" "git_sync" {
  provider = grafana.git-sync
  count    = local.grafana_cloud_git_sync_enabled ? 1 : 0

  metadata {
    uid = "observability-platform-dashboards"
  }

  spec {
    title       = "Observability Platform dashboards"
    description = "Dashboard Git Sync for ${local.environment}"
    type        = "github"
    # Grafana saves edits to a new branch and opens a PR; never "write", so protected main is not bypassed.
    workflows = ["branch"]

    sync {
      enabled          = true
      target           = "folder"
      interval_seconds = 300
    }

    github {
      url    = "https://github.com/ministryofjustice/observability-platform-dashboards"
      branch = "main"
      path   = "${local.environment}/"
    }

    connection {
      name = grafana_apps_provisioning_connection_v0alpha1.git_sync[0].metadata.uid
    }

    dynamic "commit" {
      for_each = local.grafana_cloud_git_sync_signer == null ? [] : [local.grafana_cloud_git_sync_signer]
      content {
        signing_method = "ssh"
        signer_name    = commit.value.name
        signer_email   = commit.value.email
      }
    }
  }

  dynamic "secure" {
    for_each = local.grafana_cloud_git_sync_signing_ready ? [1] : []
    content {
      commit_signing_key = {
        create = ephemeral.aws_secretsmanager_secret_version.grafana_cloud_git_sync_signing[0].secret_string
      }
    }
  }

  # Include the version ID so two versions created in the same second still trigger an update.
  secure_version = local.grafana_cloud_git_sync_signing_ready ? parseint(substr(sha256(local.grafana_cloud_git_sync_signing_current.version_id), 0, 12), 16) : null

  lifecycle {
    prevent_destroy = true

    precondition {
      condition = local.grafana_cloud_git_sync_signer == null ? true : (
        try(length(trimspace(local.grafana_cloud_git_sync_signer.name)) > 0 && length(trimspace(local.grafana_cloud_git_sync_signer.email)) > 0, false) &&
        local.grafana_cloud_git_sync_signing_current != null
      )
      error_message = "Git Sync signing requires a non-empty signer name and verified email and an AWSCURRENT commit-signing-key secret."
    }
  }
}
