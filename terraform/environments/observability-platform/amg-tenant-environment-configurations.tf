# Amazon Managed Grafana (AMG) tenant configuration only.
# Grafana Cloud tenant configuration lives in grafana-cloud-tenant-environment-configurations.tf
#
# The account schema and defaults are in modules/observability-platform/tenant-configuration.
# Only set flags that differ from the defaults:
#
#   "<account name>" = {
#     cloudwatch_enabled              = true
#     xray_enabled                    = false
#     amazon_prometheus_query_enabled = false # also needs amazon_prometheus_workspace_id
#     athena_enabled                  = false # also needs athena_config
#   }
#
# so `"<account name>" = {}` gives an account a CloudWatch data source.
locals {
  environment_configuration_amg = local.environment_configurations_amg[local.environment]
  environment_configurations_amg = {
    development = {
      tenant_configuration = {
        "modernisation-platform" = {
          identity_centre_team = "modernisation-platform"
          slack_channels       = ["mod-plat-observ-test"]
          aws_accounts = {
            "cooker-development" = {
              athena_enabled = true
              athena_config = {
                primary = {
                  database  = "grafana_db"
                  workgroup = "grafana-dashboard"
                }
              }
            }
          }
        },
        "observability-platform" = {
          identity_centre_team = "observability-platform"
          slack_channels       = ["observability-platform-development-alerts"]
          pagerduty_services   = ["observability-platform"]
          aws_accounts = {
            "observability-platform-development" = {
              xray_enabled = true
            }
          }
        }
      }
      grafana_version = "12.4"
      # AMG 12.4 migrated the default AMP source to the Amazon Prometheus plugin.
      prometheus_data_source_type     = "grafana-amazonprometheus-datasource"
      grafana_api_key_rotator_version = "1.2.3"
    }
    production = {
      tenant_configuration = {
        "observability-platform" = {
          identity_centre_team = "observability-platform"
          slack_channels       = ["observability-platform-production-alerts"]
          aws_accounts = {
            "observability-platform-production" = {
              cloudwatch_shared_with_teams = ["ccms"]
              xray_enabled                 = true
            }
          }
        },
        "analytical-platform" = {
          identity_centre_team = "analytical-platform"
          aws_accounts = {
            "analytical-platform-common-production" = {},
            "analytical-platform-compute-development" = {
              amazon_prometheus_query_enabled    = true
              amazon_prometheus_workspace_region = "eu-west-2"
              amazon_prometheus_workspace_id     = "ws-bfdd5d7a-5571-4686-bfd4-43ab07cf8d54ba"
              xray_enabled                       = true
            },
            "analytical-platform-compute-production" = {
              amazon_prometheus_query_enabled    = true
              amazon_prometheus_workspace_region = "eu-west-2"
              amazon_prometheus_workspace_id     = "ws-257796b7-4aa4-4c18-b906-6dd21e95d7b73e"
              xray_enabled                       = true
            },
            "analytical-platform-compute-test" = {
              amazon_prometheus_query_enabled    = true
              amazon_prometheus_workspace_region = "eu-west-2"
              amazon_prometheus_workspace_id     = "ws-a9d7f576-58b7-4748-b4c1-b02bbdc54a2922"
              xray_enabled                       = true
            },
            "analytical-platform-ingestion-development" = {
              xray_enabled = true
            },
            "analytical-platform-ingestion-production" = {
              xray_enabled = true
            },
            "analytical-platform-development" = {}
            "analytical-platform-production" = {
              amazon_prometheus_query_enabled    = true
              amazon_prometheus_workspace_region = "eu-west-1"
              amazon_prometheus_workspace_id     = "ws-a7b353be-244a-47e7-8054-436b41c050d932"
            },
            "analytical-platform-data-development"      = {},
            "analytical-platform-data-production"       = {},
            "analytical-platform-landing-production"    = {},
            "analytical-platform-management-production" = {}
          }
        },
        "ccms" = {
          "identity_centre_team" = "ccms-monitoring",
          "aws_accounts" = {
            "ccms-ebs-development"            = {},
            "ccms-ebs-preproduction"          = {},
            "ccms-ebs-production"             = {},
            "ccms-ebs-test"                   = {},
            "ccms-ebs-upgrade-development"    = {},
            "ccms-ebs-upgrade-test"           = {},
            "ccms-edrms-development"          = {},
            "ccms-edrms-test"                 = {},
            "ccms-edrms-preproduction"        = {},
            "ccms-edrms-production"           = {},
            "ccms-oia-development"            = {},
            "ccms-oia-test"                   = {},
            "ccms-oia-preproduction"          = {},
            "ccms-oia-production"             = {},
            "ccms-pui-development"            = {},
            "ccms-pui-test"                   = {},
            "ccms-pui-preproduction"          = {},
            "ccms-pui-production"             = {},
            "ccms-pui-internal-development"   = {},
            "ccms-pui-internal-test"          = {},
            "ccms-pui-internal-preproduction" = {},
            "ccms-pui-internal-production"    = {},
            "laa-ccms-soa-development"        = {},
            "laa-ccms-soa-test"               = {},
            "laa-ccms-soa-preproduction"      = {},
            "laa-ccms-soa-production"         = {}
          }
        },
        "dacp" = {
          "identity_centre_team" = "dts-legacy",
          "aws_accounts" = {
            "dacp-preproduction" = {},
            "dacp-production"    = {}
          }
        },
        "data-engineering" = {
          "identity_centre_team" = "data-engineering",
          "aws_accounts" = {
            "analytical-platform-data-engineering-sandboxa"   = {},
            "analytical-platform-data-engineering-production" = {}
          }
        },
        "digital-prison-reporting" = {
          "identity_centre_team" = "hmpps-digital-prison-reporting",
          "slack_channels"       = ["dpr-backend-alerts-dev", "dpr-backend-alerts-preprod", "dpr-backend-alerts-prod", "dpr-backend-alerts-test"],
          "aws_accounts" = {
            "digital-prison-reporting-development" = {
              cloudwatch_custom_namespaces = "DPRAgentCustomMetrics,DPRDataReconciliationCustom"
            },
            "digital-prison-reporting-preproduction" = {
              cloudwatch_custom_namespaces = "DPRAgentCustomMetrics,DPRDataReconciliationCustom"
            },
            "digital-prison-reporting-production" = {
              cloudwatch_custom_namespaces = "DPRAgentCustomMetrics,DPRDataReconciliationCustom"
            },
            "digital-prison-reporting-test" = {
              cloudwatch_custom_namespaces = "DPRAgentCustomMetrics,DPRDataReconciliationCustom"
            }
          }
        },
        "hmpps-datahub-restricted" = {
          "identity_centre_team" = "hmpps-datahub-restricted",
          # cloudwatch_enabled is false because the data sources are owned by the digital-prison-reporting tenant; this tenant is only granted query access to them
          "aws_accounts" = {
            "digital-prison-reporting-development" = {
              cloudwatch_enabled = false
            },
            "digital-prison-reporting-preproduction" = {
              cloudwatch_enabled = false
            },
            "digital-prison-reporting-production" = {
              cloudwatch_enabled = false
            },
            "digital-prison-reporting-test" = {
              cloudwatch_enabled = false
            }
          }
        },
        "modernisation-platform" = {
          identity_centre_team = "modernisation-platform"
          slack_channels       = ["mod-plat-observ-test"]
          aws_accounts = {
            "core-network-services-production" = {},
            "core-logging-production" = {
              athena_enabled = true
              athena_config = {
                mod-platform-cur-reports = {
                  database  = "moj-cur-athena-db"
                  workgroup = "mod-platform-cur-reports"
                }
              }
            },
            "core-security-production"        = {},
            "core-shared-services-production" = {},
            "core-vpc-production"             = {},
            "modernisation-platform"          = {}
          }
        },
        "green-ops" = {
          "identity_centre_team" = "green-ops",
          "aws_accounts" = {
            "example-development" = {
              athena_enabled = true
              athena_config = {
                primary = {
                  database  = "greenops_cur_poc"
                  workgroup = "primary"
                }
              }
            }
          }
        },
        "coat" = {
          "identity_centre_team" = "cloud-optimisation-and-accountability",
          "aws_accounts" = {
            "coat-production" = {
              athena_enabled = true
              athena_config = {
                primary = {
                  database  = "cur_v2_database"
                  workgroup = "coat_cur_report"
                }
              }
            }
          }
        },
        "eucs" = {
          "identity_centre_team" = "eucs-modern-workplace-admins",
          "aws_accounts" = {
            "eucs-appstream-development" = {},
            "eucs-appstream-production"  = {}
          }
        },
        "electronic-monitoring-data" = {
          identity_centre_team = "hmpps-electronic-monitoring-data-store"
          aws_accounts = {
            "electronic-monitoring-data-development" = {
              athena_enabled = true
              athena_config = {
                ops-monitoring = {
                  database  = "ops_monitoring_dev_dbt"
                  workgroup = "800964199911-observability-platform"
                }
              }
            },
            "electronic-monitoring-data-test" = {
              athena_enabled = true
              athena_config = {
                ops-monitoring = {
                  database  = "ops_monitoring_test_dbt"
                  workgroup = "396913731313-observability-platform"
                }
              }
            },
            "electronic-monitoring-data-preproduction" = {
              athena_enabled = true
              athena_config = {
                ops-monitoring = {
                  database  = "ops_monitoring_preprod_dbt"
                  workgroup = "443370694497-observability-platform"
                }
              }
            },
            "electronic-monitoring-data-production" = {
              athena_enabled = true
              athena_config = {
                ops-monitoring = {
                  database  = "ops_monitoring"
                  workgroup = "976799291502-observability-platform"
                }
              }
            }
          }
        }
      }
      grafana_version                 = "10.4"
      prometheus_data_source_type     = "prometheus"
      grafana_api_key_rotator_version = "1.0.10"
    }
  }
}
