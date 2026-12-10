locals {
  analytical_platform_data_production_account_id = nonsensitive(local.environment_management.account_ids["analytical-platform-data-production"])

  environment_configurations = {
    development = {
      # Optionally set a private image tag independently of the Helm chart version.
      litellm_image_tag                    = "v1.112.1-enterprise.1"
      litellm_version                      = "1.110.2"
      litellm_registry_credentials_enabled = true
      litellm_private_registry_enabled     = true
      litellm_gemini_live_defer_setup      = true
      litellm_entra_client_secret_expiry   = "05-05-2027"
      ai_gateway_hostname                  = "development.ai-gateway.justice.gov.uk"
      ai_gateway_batch_storage = {
        input_bucket_name  = "alpha-airflow-aigw-example-input"
        output_bucket_name = "alpha-airflow-aigw-example-output"
        output_kms_key_arn = "arn:aws:kms:eu-west-1:${local.analytical_platform_data_production_account_id}:key/48120119-33ea-4c0b-bf47-bbc236388eaa"
        bucket_owner       = local.analytical_platform_data_production_account_id
        region             = "eu-west-1"
      }
      ai_gateway_ingress_allowlist = [
        # VPN
        "128.77.75.64/26",  # Prisma Corporate
        "35.176.93.186/32", # GlobalProtect (Alpha)
        # Sites
        "213.121.161.112/28", # 102PF
        "51.149.2.0/24",      # 10SC
        # Development Compute
        "18.133.132.50/32",
        "18.132.51.177/32",
        "13.42.93.133/32",
        "13.42.179.104/32"
      ]
      ai_gateway_admin_ingress_allowlist = [
        # VPN
        "128.77.75.64/26",  # Prisma Corporate
        "35.176.93.186/32", # GlobalProtect (Alpha)
        # Sites
        "213.121.161.112/28", # 102PF
        "51.149.2.0/24",      # 10SC
        # GitHub Actions
        "20.58.27.30/32" # octo-production
      ]
      ai_gateway_internal_ingress_allowlist = [
        "10.0.0.0/8",   # MOJ internal network
        "172.20.0.0/16" # Cloud Platform
      ]
      ai_gateway_autoscaling = {
        min_replicas                      = 1
        max_replicas                      = 3
        target_cpu_utilization_percentage = 60
      }
      aurora_instance_class = "db.serverless"
      aurora_engine_version = "18.4"
      aurora_instances      = { writer = {} }
      aurora_serverlessv2_scaling_configuration = {
        min_capacity             = 0
        max_capacity             = 4
        seconds_until_auto_pause = 3600
      }
      elasticache_node_type = "cache.t4g.medium"

      ai_gateway_egress_policy_enabled = true

      ai_gateway_ide_block = "block"
    }
    test = {
      # Optionally set a private image tag independently of the Helm chart version.
      litellm_image_tag                    = "v1.112.1-enterprise.1"
      litellm_version                      = "1.110.2"
      litellm_registry_credentials_enabled = true
      litellm_private_registry_enabled     = true
      litellm_entra_client_secret_expiry   = "17-04-2027"
      ai_gateway_hostname                  = "test.ai-gateway.justice.gov.uk"
      ai_gateway_ingress_allowlist = [
        # VPN
        "128.77.75.64/26",  # Prisma Corporate
        "35.176.93.186/32", # GlobalProtect (Alpha)
        # Sites
        "213.121.161.112/28", # 102PF
        "51.149.2.0/24"       # 10SC
      ]
      ai_gateway_admin_ingress_allowlist = [
        # VPN
        "128.77.75.64/26",  # Prisma Corporate
        "35.176.93.186/32", # GlobalProtect (Alpha)
        # Sites
        "213.121.161.112/28", # 102PF
        "51.149.2.0/24",      # 10SC
        # GitHub Actions
        "20.58.27.30/32" # octo-production
      ]
      ai_gateway_internal_ingress_allowlist = [
        "10.0.0.0/8",   # MOJ internal network
        "172.20.0.0/16" # Cloud Platform
      ]
      ai_gateway_autoscaling = {
        min_replicas                      = 1
        max_replicas                      = 3
        target_cpu_utilization_percentage = 60
      }
      aurora_instance_class = "db.serverless"
      aurora_engine_version = "18.4"
      aurora_instances      = { writer = {} }
      aurora_serverlessv2_scaling_configuration = {
        min_capacity             = 0
        max_capacity             = 4
        seconds_until_auto_pause = 3600
      }
      elasticache_node_type = "cache.t4g.medium"

      ai_gateway_egress_policy_enabled = true
      ai_gateway_ide_block             = "count"
    }
    preproduction = {
      # Optionally set a private image tag independently of the Helm chart version.
      litellm_image_tag                    = "v1.112.1-enterprise.1"
      litellm_version                      = "1.110.2"
      litellm_registry_credentials_enabled = true
      litellm_private_registry_enabled     = true
      litellm_entra_client_secret_expiry   = "08-05-2027"
      ai_gateway_hostname                  = "preproduction.ai-gateway.justice.gov.uk"
      ai_gateway_ingress_allowlist = [
        # VPN
        "128.77.75.64/26",  # Prisma Corporate
        "35.176.93.186/32", # GlobalProtect (Alpha)
        # Sites
        "213.121.161.112/28", # 102PF
        "51.149.2.0/24"       # 10SC
      ]
      ai_gateway_admin_ingress_allowlist = [
        # VPN
        "128.77.75.64/26",  # Prisma Corporate
        "35.176.93.186/32", # GlobalProtect (Alpha)
        # Sites
        "213.121.161.112/28", # 102PF
        "51.149.2.0/24",      # 10SC
        # GitHub Actions
        "20.58.27.30/32" # octo-production
      ]
      ai_gateway_internal_ingress_allowlist = [
        "10.0.0.0/8",   # MOJ internal network
        "172.20.0.0/16" # Cloud Platform
      ]
      ai_gateway_autoscaling = {
        min_replicas                      = 1
        max_replicas                      = 3
        target_cpu_utilization_percentage = 60
      }
      aurora_instance_class                     = "db.t4g.medium"
      aurora_engine_version                     = "18.4"
      aurora_instances                          = { writer = {}, reader = {} }
      aurora_serverlessv2_scaling_configuration = null
      elasticache_node_type                     = "cache.t4g.medium"

      ai_gateway_egress_policy_enabled = true
      ai_gateway_ide_block             = "count"
    }
    production = {
      # Optionally set a private image tag independently of the Helm chart version.
      litellm_image_tag                    = "v1.112.1-enterprise.1"
      litellm_version                      = "1.110.2"
      litellm_registry_credentials_enabled = true
      litellm_private_registry_enabled     = true
      litellm_gemini_live_defer_setup      = true
      litellm_entra_client_secret_expiry   = "08-05-2027"
      ai_gateway_hostname                  = "ai-gateway.justice.gov.uk"
      ai_gateway_batch_storage = {
        input_bucket_name = "alpha-bold-pilot-rr-families"
        input_prefix      = "litellm/batch/input"
        output_prefix     = "litellm/batch/output"
        # Optional: output_bucket_name defaults to input_bucket_name when no output value is specified.
        #output_bucket_name = ""
        output_kms_key_arn = "arn:aws:kms:eu-west-1:${local.analytical_platform_data_production_account_id}:key/7da10bee-bf36-4e9a-904f-8e270f80e0d2"
        bucket_owner       = local.analytical_platform_data_production_account_id
        region             = "eu-west-1"
      }
      ai_gateway_ingress_allowlist = [
        # VPN
        "128.77.75.64/26",  # Prisma Corporate
        "35.176.93.186/32", # GlobalProtect (Alpha)
        "51.140.138.86/32", # HMCTS VPN
        "51.145.115.21/32", # HMCTS VPN
        "20.49.168.141/32", # HMCTS VPN
        "20.49.168.17/32",  # HMCTS VPN
        "20.26.80.206/32",  # HMCTS VPN
        "4.250.56.244/32",  # HMCTS VPN
        # Sites
        "213.121.161.112/28", # 102PF
        "51.149.2.0/24",      # 10SC
        # Cloud Platform
        "35.178.209.113/32",
        "3.8.51.207/32",
        "35.177.252.54/32",
        # Analytical Platform
        ## Compute
        ### Development
        "18.133.132.50/32",
        "18.132.51.177/32",
        "13.42.93.133/32",
        ### Test
        "18.134.41.36/32",
        "3.11.34.83/32",
        "18.133.37.201/32",
        ### Production
        "18.168.85.104/32",
        "13.42.220.232/32",
        "18.168.158.203/32",
        ## Tools
        ### Production
        "54.195.74.96/32",
        "79.125.36.56/32",
        "63.35.122.32/32",
        "148.139.3.8/29" # ServiceNow Sandbox
      ]
      ai_gateway_admin_ingress_allowlist = [
        # VPN
        "128.77.75.64/26",  # Prisma Corporate
        "35.176.93.186/32", # GlobalProtect (Alpha)
        # Sites
        "213.121.161.112/28", # 102PF
        "51.149.2.0/24",      # 10SC
        # GitHub Actions
        "20.58.27.30/32" # octo-production
      ]
      ai_gateway_internal_ingress_allowlist = [
        "10.0.0.0/8",   # MOJ internal network
        "172.20.0.0/16" # Cloud Platform
      ]
      ai_gateway_autoscaling = {
        min_replicas                      = 2
        max_replicas                      = 10
        target_cpu_utilization_percentage = 60
      }
      aurora_instance_class                     = "db.t4g.medium"
      aurora_engine_version                     = "18.4"
      aurora_instances                          = { writer = {}, reader = {} }
      aurora_serverlessv2_scaling_configuration = null
      elasticache_node_type                     = "cache.t4g.medium"

      ai_gateway_egress_policy_enabled = true
      ai_gateway_ide_block             = "count"
    }
  }
}
