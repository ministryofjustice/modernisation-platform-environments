variable "grafana_cloud_git_sync" {
  description = "Per-environment Git Sync opt-in. Contains only non-secret App IDs, secret identifiers and rotation versions; populate credentials out of band before enabling."
  type = map(object({
    app_id                    = string
    installation_id           = string
    private_key_secret_id     = optional(string, "grafana-cloud/git-sync/github-app-private-key")
    stack_api_token_secret_id = optional(string, "grafana-cloud/git-sync/stack-api-token")
    private_key_version       = optional(number, 1)
    sync_enabled              = optional(bool, false)
  }))
  default  = {}
  nullable = false

  validation {
    condition     = alltrue([for environment in keys(var.grafana_cloud_git_sync) : contains(["development", "production"], environment)])
    error_message = "Git Sync may only be configured for development or production."
  }

  validation {
    condition = alltrue([for config in values(var.grafana_cloud_git_sync) : config == null ? false : (
      can(regex("^[1-9][0-9]*$", config.app_id)) &&
      can(regex("^[1-9][0-9]*$", config.installation_id)) &&
      trimspace(config.private_key_secret_id) != "" &&
      trimspace(config.stack_api_token_secret_id) != "" &&
      config.private_key_version >= 1 &&
      config.private_key_version == floor(config.private_key_version)
    )])
    error_message = "Each opt-in requires numeric App and installation IDs, non-empty secret identifiers and a positive integer private_key_version."
  }
}

locals {
  grafana_cloud_git_sync = lookup(var.grafana_cloud_git_sync, local.environment, null)
}

ephemeral "aws_secretsmanager_secret_version" "grafana_cloud_git_sync_private_key" {
  count = local.grafana_cloud_git_sync == null ? 0 : 1

  secret_id = local.grafana_cloud_git_sync.private_key_secret_id
}

ephemeral "aws_secretsmanager_secret_version" "grafana_cloud_git_sync_stack_api_token" {
  count = local.grafana_cloud_git_sync == null ? 0 : 1

  secret_id = local.grafana_cloud_git_sync.stack_api_token_secret_id
}

# The existing stack provider uses a Terraform-owned token whose key is in state.
# Git Sync instead uses an out-of-band token, read only for the current operation.
provider "grafana" {
  alias    = "git-sync"
  url      = grafana_cloud_stack.observability_platform.url
  stack_id = grafana_cloud_stack.observability_platform.id
  auth     = local.grafana_cloud_git_sync == null ? null : ephemeral.aws_secretsmanager_secret_version.grafana_cloud_git_sync_stack_api_token[0].secret_string
}

resource "grafana_apps_provisioning_connection_v0alpha1" "git_sync" {
  provider = grafana.git-sync
  count    = local.grafana_cloud_git_sync == null ? 0 : 1

  metadata {
    uid = "observability-platform-dashboards-github"
  }

  spec {
    title       = "Observability Platform dashboards GitHub App"
    description = "GitHub App connection for ${local.environment} dashboard Git Sync"
    type        = "github"
    # Grafana canonicalises GitHub connection URLs to this installation URL.
    url = "https://github.com/settings/installations/${local.grafana_cloud_git_sync.installation_id}"

    github {
      app_id          = local.grafana_cloud_git_sync.app_id
      installation_id = local.grafana_cloud_git_sync.installation_id
    }
  }

  secure {
    private_key = {
      create = base64encode(ephemeral.aws_secretsmanager_secret_version.grafana_cloud_git_sync_private_key[0].secret_string)
    }
  }
  secure_version = local.grafana_cloud_git_sync.private_key_version

  lifecycle {
    prevent_destroy = true
  }
}

resource "grafana_apps_provisioning_repository_v0alpha1" "git_sync" {
  provider = grafana.git-sync
  count    = local.grafana_cloud_git_sync == null ? 0 : 1

  metadata {
    uid = "observability-platform-dashboards"
  }

  spec {
    title       = "Observability Platform dashboards"
    description = "Read-only dashboard Git Sync for ${local.environment}"
    type        = "github"
    workflows   = []

    sync {
      enabled          = local.grafana_cloud_git_sync.sync_enabled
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
  }

  lifecycle {
    prevent_destroy = true
  }
}
