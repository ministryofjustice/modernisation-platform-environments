# Terraform configuration data for environments in delius-mis development account

locals {
  environment_config_dev = {
    legacy_engineering_vpc_cidr            = "10.161.98.0/25"
    legacy_counterpart_vpc_cidr            = "10.162.32.0/20"
    data_factory_sandbox_vpc_cidr          = "10.26.16.0/21"
    legacy_ad_domain_name                  = null
    legacy_dns_ip_addrs                    = []
    legacy_resolver_ip_addrs               = ["10.162.33.11", "10.162.38.123", "10.162.43.195"]
    legacy_nextcloud_efs_dns_name          = "fs-92b7c763.efs.eu-west-2.amazonaws.com"
    legacy_nextcloud_efs_id                = "fs-92b7c763"
    ad_domain_name                         = "delius-mis-dev.internal"
    ad_trust_domain_name                   = "azure.noms.root"
    ad_trust_dc_cidrs                      = module.ip_addresses.active_directory_cidrs.azure.domain_controllers
    ad_trust_dns_ip_addrs                  = module.ip_addresses.mp_ips.ad_fixngo_azure_domain_controllers
    core_shared_services_vpc_cidr          = module.ip_addresses.mp_cidr["core-shared-services-non-live-data"]
    ec2_user_ssh_key                       = file("${path.module}/files/.ssh/${terraform.workspace}/ec2-user.pub.lostprivatekey")
    lb_additional_allowed_public_cidrs     = module.ip_addresses.mp_cidrs.non_live_eu_west_nat
    migration_environment_full_name        = "dmd-mis-dev"
    migration_environment_abbreviated_name = "dmd"
    migration_environment_short_name       = "mis-dev"
    migration_environment_private_cidr     = ["10.162.32.0/22", "10.162.36.0/22", "10.162.40.0/22"]
    migration_environment_db_cidr          = ["10.162.110.0/25", "10.162.108.0/24", "10.162.109.0/24"]
    cloudwatch_alarm_schedule              = true
    cloudwatch_alarm_disable_time          = "20:45"
    cloudwatch_alarm_enable_time           = "06:15"
    cloudwatch_alarm_disable_weekend       = true
  }

  bastion_config_dev = {
    extra_user_data_content = "yum install -y openldap-clients"
  }

  boe_efs_config_dev = {
    availability_zone_name = "eu-west-2a"
    mount_targets_subnet_ids = {
      single-az = data.aws_subnets.shared-private-a.ids[0]
    }
    # For multi-az, use:
    # availability_zone_name = null
    # mount_targets_subnet_ids = {
    #   multi-az-a = data.aws_subnets.shared-private-a.ids[0]
    #   multi-az-b = data.aws_subnets.shared-private-b.ids[0]
    #   multi-az-c = data.aws_subnets.shared-private-c.ids[0]
    # }
  }
  bcs_config_dev = {
    instance_count = 1
    ami_name       = "base_rhel_8_5_2023-07-01T00-00-47.469Z"
    ami_owner      = local.environment_management.account_ids["core-shared-services-production"]
    ansible_branch = "main"
    ebs_volumes = {
      "/dev/sda1" = { label = "root", size = 150, type = "gp3" } # 100GB would be OK
      "/dev/sdb"  = { label = "data", size = 100, type = "gp3" }
      "/dev/sdc"  = { label = "data", size = 100, type = "gp3" }
      "/dev/sds"  = { label = "swap", size = 8, type = "gp3" }
    }
    ebs_volumes_config = {}

    instance_config = {
      associate_public_ip_address  = false
      disable_api_termination      = false
      disable_api_stop             = false
      instance_type                = "m6i.xlarge"
      metadata_endpoint_enabled    = "enabled"
      key_name                     = null
      metadata_options_http_tokens = "required"
      monitoring                   = true
      ebs_block_device_inline      = true

      tags = {
        backup  = true
        os-type = "linux"
      }
    }
  }

  bps_config_dev = {
    instance_count = 1
    ami_name       = "base_rhel_8_5_2023-07-01T00-00-47.469Z"
    ami_owner      = local.environment_management.account_ids["core-shared-services-production"]
    ansible_branch = "TM-1748/ndmis/rebuild-bip-as-linux-v2"
    ebs_volumes = {
      "/dev/sda1" = { label = "root", size = 100, type = "gp3" }
      "/dev/sdb"  = { label = "data", size = 100, type = "gp3" }
      "/dev/sdc"  = { label = "data", size = 100, type = "gp3" }
      "/dev/sds"  = { label = "swap", size = 8, type = "gp3" }
    }
    ebs_volumes_config = {}

    instance_config = {
      associate_public_ip_address  = false
      disable_api_termination      = false
      disable_api_stop             = false
      instance_type                = "m6i.xlarge"
      metadata_endpoint_enabled    = "enabled"
      key_name                     = null
      metadata_options_http_tokens = "required"
      monitoring                   = true
      ebs_block_device_inline      = true

      tags = {
        backup  = true
        os-type = "linux"
      }
    }
  }

  bws_config_dev = {
    instance_count = 1
    ami_name       = "base_rhel_8_5_2023-07-01T00-00-47.469Z"
    ami_owner      = local.environment_management.account_ids["core-shared-services-production"]
    ansible_branch = "TM-1748/ndmis/rebuild-bip-as-linux-v2"
    ebs_volumes = {
      "/dev/sda1" = { label = "root", size = 100, type = "gp3" }
      "/dev/sdb"  = { label = "data", size = 100, type = "gp3" }
      "/dev/sdc"  = { label = "data", size = 100, type = "gp3" }
      "/dev/sds"  = { label = "swap", size = 8, type = "gp3" }
    }
    ebs_volumes_config = {}

    instance_config = {
      associate_public_ip_address  = false
      disable_api_termination      = false
      disable_api_stop             = false
      instance_type                = "r6i.large"
      metadata_endpoint_enabled    = "enabled"
      key_name                     = null
      metadata_options_http_tokens = "required"
      monitoring                   = true
      ebs_block_device_inline      = true

      tags = {
        backup  = true
        os-type = "linux"
      }
    }
  }

  dis_config_dev = {
    instance_count    = 1
    ami_name          = "delius_mis_windows_server_patch_2025-10-01T13-00-02.504Z"
    computer_name     = "NDMIS-DEV-DIS" # 15 char limit
    powershell_branch = "TM-1799/delius/add-domaininfo-to-powershell"

    ebs_volumes = {
      "/dev/sda1" = { label = "root", size = 100 }
      "xvdd"      = { label = "data", size = 300 }
    }

    ebs_volumes_config = {
      data = {
        iops       = 3000
        throughput = 125
        type       = "gp3"
      }
      root = {
        iops       = 3000
        throughput = 125
        type       = "gp3"
      }
    }

    instance_config = {
      associate_public_ip_address  = false
      disable_api_termination      = false
      disable_api_stop             = false
      instance_type                = "t3.xlarge"
      metadata_endpoint_enabled    = "enabled"
      key_name                     = null
      metadata_options_http_tokens = "required"
      monitoring                   = true
      ebs_block_device_inline      = true

      private_dns_name_options = {
        enable_resource_name_dns_aaaa_record = false
        enable_resource_name_dns_a_record    = true
        hostname_type                        = "resource-name"
      }

      tags = {
        backup  = true
        os-type = "windows"
      }
    }
  }
  # automation test instance only - do not use
  auto_config_dev = {
    instance_count = 0
    ami_name       = "delius_mis_windows_server_patch_2025-*"
    ebs_volumes = {
      "/dev/sda1" = { label = "root", size = 150 } # root volume
      "xvdd"      = { label = "data", size = 300 } # D:\ App drive
    }
    ebs_volumes_config = {
      data = {
        iops       = 3000
        throughput = 125
        type       = "gp3"
      }
      root = {
        iops       = 3000
        throughput = 125
        type       = "gp3"
      }
    }
    instance_config = {
      associate_public_ip_address  = false
      disable_api_termination      = false
      disable_api_stop             = false
      instance_type                = "t2.xlarge" # see TM-1305
      metadata_endpoint_enabled    = "enabled"
      key_name                     = null
      metadata_options_http_tokens = "required"
      monitoring                   = false
      ebs_block_device_inline      = true

      private_dns_name_options = {
        enable_resource_name_dns_aaaa_record = false
        enable_resource_name_dns_a_record    = true
        hostname_type                        = "resource-name"
      }

      tags = {
        backup      = false
        server-type = "MISDis"
        os-type     = "windows"
      }
    }
  }

  # new DFI instance config to differentiate from DIS
  dfi_config_dev = {
    instance_count = 1
    ami_name       = "delius_mis_windows_server_patch_2025-07-09T12-56-15.901Z"
    ebs_volumes = {
      "/dev/sda1" = { label = "root", size = 150 } # root volume
      "xvdd"      = { label = "data", size = 300 } # D:\ App drive
    }
    ebs_volumes_config = {
      data = {
        iops       = 3000
        throughput = 125
        type       = "gp3"
      }
      root = {
        iops       = 3000
        throughput = 125
        type       = "gp3"
      }
    }
    instance_config = {
      associate_public_ip_address  = false
      disable_api_termination      = false
      disable_api_stop             = false
      ebs_optimized                = false
      instance_type                = "t3.xlarge" # no capacity for t2
      metadata_endpoint_enabled    = "enabled"
      key_name                     = null
      metadata_options_http_tokens = "required"
      monitoring                   = false
      ebs_block_device_inline      = true

      private_dns_name_options = {
        enable_resource_name_dns_aaaa_record = false
        enable_resource_name_dns_a_record    = true
        hostname_type                        = "resource-name"
      }

      tags = {
        backup  = true
        os-type = "windows"
      }
    }
  }

  # base config for each database
  base_db_config_dev = {
    instance_type          = "m7i.large"
    primary_instance_count = 1
    standby_instance_count = 0
    ami_name_regex         = "^delius_core_ol_8_5_oracle_db_19c_patch_2024-01-31T16-06-00.575Z"

    instance_policies = {
      "business_unit_kms_key_access" = aws_iam_policy.business_unit_kms_key_access
    }

    ebs_volumes = {
      "/dev/sdb" = { label = "app", size = 200 } # /u01
      "/dev/sdc" = { label = "app", size = 100 } # /u02
      "/dev/sde" = { label = "data" }            # DATA
      "/dev/sdf" = { label = "flash" }           # FLASH
      "/dev/sds" = { label = "swap" }
    }
    ebs_volume_config = {
      app = {
        iops       = 3000
        throughput = 125
        type       = "gp3"
      }
      data = {
        iops       = 3000
        throughput = 125
        type       = "gp3"
        total_size = 100
      }
      flash = {
        iops       = 3000
        throughput = 125
        type       = "gp3"
        total_size = 100
      }
    }
    ansible_user_data_config = {
      branch               = "main"
      ansible_repo         = "modernisation-platform-configuration-management"
      ansible_repo_basedir = "ansible"
      ansible_args         = "oracle_19c_install"
    }
    tags = { os-type = "linux" }
  }

  # use slightly different config for each database
  dsd_db_config_dev = local.base_db_config_dev

  boe_db_config_dev = local.base_db_config_dev

  mis_db_config_dev = merge(local.base_db_config_dev, {
    ebs_volume_config = {
      data = {
        iops       = 5000
        total_size = 500
      }
      flash = {
        total_size = 500
      }
    }
  })

  dfi_report_bucket_config_dev = {
    bucket_policy_enabled = true
  }

  fsx_config_dev = {
    storage_capacity     = 100
    throughtput_capacity = 16
  }

  acm_certificate_dev = {
    domain_name                         = "modernisation-platform.service.justice.gov.uk"
    external_validation_records_created = true
    additional_subject_alternate_names  = []
  }

  lb_config_dev = {
    bucket_policy_enabled = true
    bws_lb_rule_priority  = 1300
    maintenance_message   = "NDMIS Reporting Dev is rarely used so is started on demand. Please contact <a href=\"https://moj.enterprise.slack.com/archives/C032BQQHJE5\">#ask-probation-hosting</a> slack channel if you need the environment starting."
  }

  datasync_config_dev = {
    source_s3_bucket_arn = "arn:aws:s3:::eu-west-2-delius-mis-dev-dfi-extracts" # differs per environment
  }

  db_backup_config_dev = {
    object_lock_days             = 3
    expire_current_after_days    = 80
    expire_noncurrent_after_days = 10
  }

  ssm_patching_dev = {
    bip1_baseline_approve_until_date  = "2026-12-11"
    bods1_baseline_approve_until_date = "2026-12-11"
  }
}

