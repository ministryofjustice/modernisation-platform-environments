# Grafana Cloud (GC) tenant configuration only.
# Amazon Managed Grafana tenant configuration lives in amg-tenant-environment-configurations.tf
#
# The schema, defaults and validation are in modules/grafana-cloud/tenant-configuration. A tenant
# has an optional `github_team`, which gives it a Grafana team and folder (grafana-cloud-sso.tf),
# and the AWS accounts it owns, keyed by account name. An account belongs to one tenant;
# `shared_with_tenants` lets other tenants' teams query it too. The defaults are:
#
#   "<account name>" = {
#     pdc_enabled         = false # opt in; must match the tenant module's grafana_cloud.pdc_agent.enabled
#     metric_streams_enabled = false # opt in; must match the tenant module's grafana_cloud.metric_streams.enabled
#     shared_with_tenants = []
#     cloudwatch          = { enabled = true, custom_namespaces = [] }
#     xray                = { enabled = false }
#     # Optional, with no default: adds an Amazon Managed Service for Prometheus data source
#     # amazon_prometheus = { workspace_id = "ws-...", region = "eu-west-2" }
#   }
#
# so `"<account name>" = {}` gives an account a CloudWatch data source (grafana-cloud-data-sources.tf).
# Set `pdc_enabled = true` only for accounts with private data sources to query, which gives them a
# PDC network (grafana-cloud-pdc-accounts.tf). AWS data sources use the account's `grafana-cloud`
# role, created by the tenant module.
locals {
  environment_configuration_gc = local.environment_configurations_gc[local.environment]
  environment_configurations_gc = {
    development = {
      pdc_token_rotator = {
        image_digest      = "sha256:e5f367b6af986020ff291b095f7ef0a44f56c7c7acd241fbaaae9484c81884c2" # v0.1.0-alpha.6
        bootstrap_enabled = true
      }
      pdc_failure_alerts = {
        slack_channel_id = "C06ALD6LX55"
      }
      tenant_configuration = {
        "observability-platform" = {
          github_team = "observability-platform"
          aws_accounts = {
            # No AWS data sources yet: observability-platform.tf calls the tenant module without
            # grafana_cloud.stack, so this account's grafana-cloud role trusts the production stack.
            "observability-platform-development" = {
              cloudwatch = { enabled = false }
            }
            # Modernisation Platform sandbox accounts, used to test the tenant module and its PDC agent.
            "sprinkler-development" = {
              pdc_enabled = true
              xray        = { enabled = true }
            }
            "cooker-development" = {
              pdc_enabled = true
              # Trial of the tenant module's CloudWatch metric streams (grafana-cloud-metric-streams.tf)
              metric_streams_enabled = true
            }
          }
        }
        # Other CP3 accounts belong in the future production stack, not this one.
        # The cloud-platform team already has query access via grafana-cloud-sso.tf.
        "cloud-platform" = {
          aws_accounts = {
            "cloud-platform-development" = { pdc_enabled = true }
          }
        }
      }
    }
    production = {
      pdc_token_rotator = {
        image_digest      = "sha256:e5f367b6af986020ff291b095f7ef0a44f56c7c7acd241fbaaae9484c81884c2" # v0.1.0-alpha.6
        bootstrap_enabled = true
      }
      pdc_failure_alerts = {
        slack_channel_id = "C06RA6C52TW"
      }
      tenant_configuration = {
        # The Cloud Platform and Container Platform accounts that use the production Grafana Cloud
        # stack. Each is bootstrapped centrally before its tenant module enables the PDC agent. The
        # cloud-platform team already has query access through grafana-cloud-sso.tf,
        # which maps container-platform-* accounts to it. Apply only after both rotator credentials
        # have been uploaded (docs/grafana-cloud/pdc-token-rotation.md).
        "cloud-platform" = {
          aws_accounts = {
            "cloud-platform-preproduction" = { pdc_enabled = true }
            "cloud-platform-nonlive"       = { pdc_enabled = true }
            "cloud-platform-live"          = { pdc_enabled = true }
            # Each container-platform account gets an "<account>-amp" data source once CP3 has created
            # its Amazon Managed Service for Prometheus workspace; until then lookup returns null and
            # there is no data source. See gc_cloud_platform_amp below.
            "container-platform-octo-nonlive" = {
              pdc_enabled       = true
              amazon_prometheus = lookup(local.gc_cloud_platform_amp, "container-platform-octo-nonlive", null)
            }
            "container-platform-octo-live" = {
              pdc_enabled       = true
              amazon_prometheus = lookup(local.gc_cloud_platform_amp, "container-platform-octo-live", null)
            }
            "container-platform-laa-nonlive" = {
              pdc_enabled       = true
              amazon_prometheus = lookup(local.gc_cloud_platform_amp, "container-platform-laa-nonlive", null)
            }
            "container-platform-laa-live" = {
              pdc_enabled       = true
              amazon_prometheus = lookup(local.gc_cloud_platform_amp, "container-platform-laa-live", null)
            }
            "container-platform-hmpps-nonlive" = {
              pdc_enabled       = true
              amazon_prometheus = lookup(local.gc_cloud_platform_amp, "container-platform-hmpps-nonlive", null)
            }
            "container-platform-hmpps-live" = {
              pdc_enabled       = true
              amazon_prometheus = lookup(local.gc_cloud_platform_amp, "container-platform-hmpps-live", null)
            }
            "container-platform-cd-nonlive" = {
              pdc_enabled       = true
              amazon_prometheus = lookup(local.gc_cloud_platform_amp, "container-platform-cd-nonlive", null)
            }
            "container-platform-cd-live" = {
              pdc_enabled       = true
              amazon_prometheus = lookup(local.gc_cloud_platform_amp, "container-platform-cd-live", null)
            }
          }
        }
      }
    }
  }
}

# Amazon Managed Service for Prometheus workspaces in the Cloud Platform (CP3) accounts.
#
# CP3's cluster-components creates a workspace in a business-unit account once that account's
# amp_enabled flag is true in cloud-platform/business-units.json, and publishes its ID to
# core-shared-services-production at /platforms/cloud-platform/amp/<account>/workspace-id
# (cloud-platform/cluster-components/amp.tf). The CP3 hub Grafana reads the same parameters.
#
# This reads every parameter under that path in one call, so an account whose workspace doesn't
# exist yet is simply missing from the result: it fails nothing, and its lookup above returns null.
# A data source appears on the first apply of this environment after CP3 publishes the ID, and goes
# again if CP3 removes the workspace and its parameter. Reading by ID, rather than hard-coding it,
# also keeps the data source right when CP3 rebuilds a workspace.
#
# Production only: the development stack has no CP3 accounts. Both environments are in the
# platforms business unit, whose shared-configuration-access role can read /platforms/*.
locals {
  gc_cloud_platform_amp_path = "/${lower(local.vpc_name)}/cloud-platform/amp/"
}

data "aws_ssm_parameters_by_path" "gc_cloud_platform_amp" {
  count    = local.environment == "production" ? 1 : 0
  provider = aws.shared-configuration-access

  path      = local.gc_cloud_platform_amp_path
  recursive = true
}

locals {
  # Account name => amazon_prometheus settings, for the tenant configuration above. The provider
  # marks parameter values sensitive; workspace IDs aren't secret, and a sensitive value here would
  # make the whole tenant configuration sensitive and unusable in for_each.
  gc_cloud_platform_amp = {
    for index, name in try(data.aws_ssm_parameters_by_path.gc_cloud_platform_amp[0].names, []) :
    trimsuffix(trimprefix(name, local.gc_cloud_platform_amp_path), "/workspace-id") => {
      workspace_id = nonsensitive(data.aws_ssm_parameters_by_path.gc_cloud_platform_amp[0].values[index])
      region       = "eu-west-2"
    }
    if endswith(name, "/workspace-id")
  }
}

# Applies the defaults and validation
module "grafana_cloud_tenant_configuration" {
  source = "./modules/grafana-cloud/tenant-configuration"

  tenants = local.environment_configuration_gc.tenant_configuration
}

locals {
  gc_tenants  = module.grafana_cloud_tenant_configuration.tenants
  gc_accounts = module.grafana_cloud_tenant_configuration.accounts
}
