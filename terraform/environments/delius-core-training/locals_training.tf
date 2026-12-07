# tags demonstrate inheritance due to merges in the module
locals {
  environment_config_training = {
    migration_environment_private_cidr     = ["10.162.100.0/22", "10.162.104.0/22", "10.160.96.0/22"]
    migration_environment_vpc_cidr         = "10.162.96.0/20"
    migration_environment_db_cidr          = ["10.162.110.0/25", "10.162.108.0/24", "10.162.109.0/24"]
    migration_environment_full_name        = "del-training"
    migration_environment_abbreviated_name = "del"
    migration_environment_short_name       = "training"
    legacy_engineering_vpc_cidr            = "10.160.98.0/25"
    ec2_user_ssh_key                       = file("${path.module}/files/.ssh/training/ec2-user.pub")
    homepage_path                          = "/"
    has_mis_environment                    = false
  }

  ldap_config_training = {
    name                        = "ldap"
    encrypted                   = true
    migration_source_account_id = "330914586320"
    migration_lambda_role       = "ldap-data-migration-lambda-role"
    efs_throughput_mode         = "elastic"
    efs_provisioned_throughput  = null
    efs_backup_schedule         = "cron(0 19 * * ? *)",
    efs_backup_retention_period = "30"
    port                        = 389
    tls_port                    = 636
    desired_count               = 1
    log_retention               = 7
  }


  db_config_training = {
    instance_type  = "r7i.4xlarge"
    ami_name_regex = "^delius_core_ol_8_5_oracle_db_19c_patch_2024-06-04T11-24-58.162Z"
    pinned_ami_id  = "ami-02fea771e141d2b76"
    instance_policies = {
      "business_unit_kms_key_access" = aws_iam_policy.business_unit_kms_key_access
    }
    primary_instance_count = 1
    standby_count          = 0
    ebs_volumes = {
      "/dev/sdb" = { label = "app", size = 200 } # /u01
      "/dev/sdc" = { label = "app", size = 100 } # /u02
      "/dev/sdd" = { label = "data" }            # DATA
      "/dev/sde" = { label = "data" }            # DATA
      "/dev/sdf" = { label = "data" }            # DATA
      "/dev/sdg" = { label = "data" }            # DATA
      "/dev/sdh" = { label = "data" }            # DATA
      "/dev/sdi" = { label = "flash" }           # FLASH
      "/dev/sdj" = { label = "flash" }           # FLASH
      "/dev/sdk" = { label = "flash" }           # FLASH
      "/dev/sds" = { label = "swap" }
    }
    ebs_volume_config = {
      app = {
        iops       = 8000
        throughput = 125
        type       = "gp3"
      }
      data = {
        iops       = 8000
        throughput = 700
        type       = "gp3"
        total_size = 10000
      }
      flash = {
        iops       = 3000
        throughput = 700
        type       = "gp3"
        total_size = 6000
      }
    }
    ansible_user_data_config = {
      branch               = "main"
      ansible_repo         = "modernisation-platform-configuration-management"
      ansible_repo_basedir = "ansible"
      ansible_args         = "oracle_19c_install"
    }
    database_name = "change_me"
    database_port = local.db_port
  }

  delius_microservices_configs_training = {
    # Weblogic/EIS ECS config managed here: https://github.com/ministryofjustice/delius-releases
    weblogic = {
      ec2_instance_type = "r7i.xlarge"
      ami_id            = "ami-0ae744f4dd5f7bf4b"
      asg_min_size      = 1
      asg_max_size      = 1
    }

    weblogic_eis = {
      ec2_instance_type = "r7i.xlarge"
      ami_id            = "ami-0ae744f4dd5f7bf4b"
      asg_min_size      = 1
      asg_max_size      = 1
    }

    pwm = {
      image_tag        = "8250538047-1"
      container_port   = 8080
      container_cpu    = 8192
      container_memory = 16384
    }

    ldap = {
      image_tag        = "6.8.4-latest"
      container_port   = 389
      slapd_log_level  = "conns,config,stats,stats2"
      container_cpu    = 16384
      container_memory = 32768
    }

    sfs = {
      container_cpu    = 2048
      container_memory = 4096
    }
  }

  bastion_config_training = {
    business_unit           = local.vpc_name
    subnet_set              = local.subnet_set
    environment             = local.environment
    extra_user_data_content = "yum install -y openldap-clients"
  }

  dms_config_training = {
    deploy_dms                 = false
    replication_enabled        = false
    replication_instance_class = "dms.t3.medium"
    engine_version             = "3.5.4"
    # This map overlaps with the Ansible database configuration in delius-environment-configuration-management/ansible/group_vars
    # Please ensure any changes made here are consistent with Ansible variables.
    audit_source_endpoint = {
      read_host     = "standbydb1"
      read_database = "PRENDAS1"
    }

    audit_target_endpoint = {
      write_environment = "prod" # Until production exists set dummy replication target
      write_database    = "NONE" # Remove this dummy attribute once production target exists
    }

    user_source_endpoint = { # Set this map to {} once production exists
      read_host     = "primarydb"
      read_database = "NONE"
    }

    user_target_endpoint = {
      write_database = "PRENDA"
    }

    # Auditing from the Pre-Prod environment is considered production data
    is-production = true
  }

  db_backup_config_training = {
    object_lock_days             = 54
    expire_current_after_days    = 800
    expire_noncurrent_after_days = 10
    transition = [
      {
        days          = 30
        storage_class = "STANDARD_IA"
        }, {
        days          = 90
        storage_class = "GLACIER"
      }
    ]
  }
}
