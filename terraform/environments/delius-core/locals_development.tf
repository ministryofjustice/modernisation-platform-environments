# Terraform configuration data for environments in delius-core development account

# Sample data
# tags demonstrate inheritance due to merges in the module
locals {
  environment_config_dev = {
    migration_environment_private_cidr     = ["10.162.32.0/22", "10.162.36.0/22", "10.162.40.0/22"]
    migration_environment_vpc_cidr         = "10.162.32.0/20"
    migration_environment_db_cidr          = ["10.162.44.0/24", "10.162.45.0/24", "10.162.46.0/25"]
    cortex_broker_cidrs                    = []
    migration_environment_full_name        = "dmd-mis-dev"
    migration_environment_abbreviated_name = "dmd"
    migration_environment_short_name       = "mis-dev"
    legacy_engineering_vpc_cidr            = "10.161.98.0/25"
    ec2_user_ssh_key                       = file("${path.module}/files/.ssh/dev/ec2-user.pub")
    homepage_path                          = "/NDelius-war/delius/JSP/homepage.xhtml"
    has_mis_environment                    = true
  }

  ldap_config_dev = {
    name                        = "ldap"
    encrypted                   = true
    migration_source_account_id = "479759138745"
    migration_lambda_role       = "ldap-data-migration-lambda-role"
    efs_throughput_mode         = "bursting"
    efs_provisioned_throughput  = null
    efs_backup_schedule         = "cron(0 19 * * ? *)",
    efs_backup_retention_period = "30"
    port                        = 389
    tls_port                    = 636
    desired_count               = 1
    log_retention               = 7
  }

  db_config_dev = {
    instance_type  = "m7i.large"
    ami_name_regex = "^delius_core_ol_8_5_oracle_db_19c_patch_2024-01-31T16-06-00.575Z"
    pinned_ami_id  = "ami-0dd96e2b8b5825449"

    instance_policies = {
      "business_unit_kms_key_access" = aws_iam_policy.business_unit_kms_key_access
    }
    primary_instance_count = 1
    standby_count          = 2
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
        total_size = 500
      }
      flash = {
        iops       = 3000
        throughput = 125
        type       = "gp3"
        total_size = 500
      }
    }
    ansible_user_data_config = {
      branch               = "main"
      ansible_repo         = "modernisation-platform-configuration-management"
      ansible_repo_basedir = "ansible"
      ansible_args         = "oracle_19c_install"
    }
    database_name = "DMDNDA"
    database_port = local.db_port
  }

  delius_microservices_configs_dev = {
    # Weblogic/EIS ECS config managed here: https://github.com/ministryofjustice/delius-releases
    weblogic = {
      ec2_instance_type = "r7i.large"
      ami_id            = "ami-0ae744f4dd5f7bf4b"
      asg_min_size      = 1
      asg_max_size      = 1
    }

    weblogic_eis = {
      ec2_instance_type = "r7i.large"
      ami_id            = "ami-0ae744f4dd5f7bf4b"
      asg_min_size      = 1
      asg_max_size      = 1
    }

    pwm = {
      image_tag        = "8250538047-1"
      container_port   = 8080
      container_cpu    = 512
      container_memory = 1024
    }

    ldap = {
      image_tag        = "6.9.4-44518512182-1"
      container_port   = 389
      slapd_log_level  = "stats"
      container_cpu    = 512
      container_memory = 1024
    }

    sfs = {
      container_cpu    = 2048
      container_memory = 4096
    }

    oracle_observer = {
      image_tag        = "latest"
      container_cpu    = 512
      container_memory = 1024
    }
  }

  bastion_config_dev = {
    business_unit           = local.vpc_name
    subnet_set              = local.subnet_set
    environment             = local.environment
    extra_user_data_content = "yum install -y openldap-clients"
  }

  dms_config_dev = {
    deploy_dms                 = true
    replication_instance_class = "dms.t3.small"
    engine_version             = "3.5.4"
    # This map overlaps with the Ansible database configuration in delius-environment-configuration-management/ansible/group_vars
    # Please ensure any changes made here are consistent with Ansible variables.
    audit_source_endpoint = {
      read_host     = "standbydb2"
      read_database = "${local.db_config_dev.database_name}S2"
    }
    audit_target_endpoint = {
      write_environment = "test"
    }
    user_source_endpoint = {}
    user_target_endpoint = {
      write_database = local.db_config_dev.database_name
    }
    is-production = false
    # Times must be specified in UTC
    disable_latency_alarms = {
      start_time      = "19:59"
      end_time        = "06:45"
      disable_weekend = true
    }
  }

  db_backup_config_dev = {
    object_lock_days             = 3
    expire_current_after_days    = 80
    expire_noncurrent_after_days = 10
  }

  aws_health_lambda_configuration_development = {
    enabled               = local.is-development
    aws_health_lambda_arn = "arn:aws:lambda:eu-west-2:${local.environment_management.account_ids["platform-operations-production"]}:function:github-project-issue-generator-trigger"
    rule_name             = "ForwardAllHealthEvents"
  }

  aws_securityhub_lambda_configuration_development = {
    enabled                    = local.is-development
    aws_securityhub_lambda_arn = "arn:aws:lambda:eu-west-2:${local.environment_management.account_ids["platform-operations-production"]}:function:securityhub-finding-issue-generator-lambda"
    rule_name                  = "ForwardAllSecurityHubFindings"
  }
}
