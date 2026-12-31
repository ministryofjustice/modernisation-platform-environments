locals {

  # these should align with the patch-manager-run-patch crons below so the same
  # set of patches are applied to both patchgroup1 and patchgroup2
  patch_baselines_approve_after_days = {
    development = {
      patchgroup1 = 6 # Tue (to pick up Patch-Tuesday from previous week)
      patchgroup2 = 8 # Thu
    }
    test = {
      patchgroup1 = 6 # Tue
      patchgroup2 = 8 # Thu
    }
    preproduction = {
      patchgroup1 = 7 # Wed
      patchgroup2 = 8 # Thu
    }
    production = {
      patchgroup1 = 13 # Tue (patches will have spent 1 week in lower environments)
      patchgroup2 = 15 # Thu
    }
  }

  # non-prod environments typically up 7am - 7pm
  # - Windows definition applied daily (tag os-type = Windows)
  # - OS Patching  applied weekly (opt-in tag run-patch-baseline = weekly and Patch Group = patchgroup1 or patchgroup2)
  # - SSM Agent    updated weekly (opt-in tag update-ssm-agent = patchgroup1 or patchgroup2) 
  # - App Patching applied weekly (opt-in tag update-configuration-management = patchgroup1 or patchgroup2)
  #
  # patchgroup1: OS patching on day1 (TUE or WED), SSMAgent/ConfigManagement on day2 (THU)
  # patchgroup2: OS patching on day2 (THU),        SSMAgent/ConfigManagement on day1 (TUE or WED)
  ssm_schedule_expressions = {
    development = {
      install-windows-definition-updates          = "cron(15 7 ? * * *)"
      patch-manager-run-patch-baseline-group1     = "cron(30 7 ? * TUE *)"
      patch-manager-run-patch-baseline-group2     = "cron(30 7 ? * THU *)"
      update-ssm-agent-patchgroup1                = "cron(30 7 ? * THU *)"
      update-ssm-agent-patchgroup2                = "cron(30 7 ? * TUE *)"
      update-configuration-management-patchgroup1 = "cron(45 7 ? * THU *)"
      update-configuration-management-patchgroup2 = "cron(45 7 ? * TUE *)"
      update-configuration-management-daily       = "cron(00 8 ? * * *)"
    }
    test = {
      install-windows-definition-updates          = "cron(15 7 ? * * *)"
      patch-manager-run-patch-baseline-group1     = "cron(30 7 ? * TUE *)"
      patch-manager-run-patch-baseline-group2     = "cron(30 7 ? * THU *)"
      update-ssm-agent-patchgroup1                = "cron(30 7 ? * THU *)"
      update-ssm-agent-patchgroup2                = "cron(30 7 ? * TUE *)"
      update-configuration-management-patchgroup1 = "cron(45 7 ? * THU *)"
      update-configuration-management-patchgroup2 = "cron(45 7 ? * TUE *)"
      update-configuration-management-daily       = "cron(00 8 ? * * *)"
    }
    preproduction = {
      install-windows-definition-updates          = "cron(15 7 ? * * *)"
      patch-manager-run-patch-baseline-group1     = "cron(30 7 ? * WED *)"
      patch-manager-run-patch-baseline-group2     = "cron(30 7 ? * THU *)"
      update-ssm-agent-patchgroup1                = "cron(30 7 ? * THU *)"
      update-ssm-agent-patchgroup2                = "cron(30 7 ? * WED *)"
      update-configuration-management-patchgroup1 = "cron(45 7 ? * THU *)"
      update-configuration-management-patchgroup2 = "cron(45 7 ? * WED *)"
      update-configuration-management-daily       = "cron(00 8 ? * * *)"
    }
    production = {
      install-windows-definition-updates          = "cron(00 01 ? * * *)"
      patch-manager-run-patch-baseline-group1     = "cron(00 03 ? * TUE *)"
      patch-manager-run-patch-baseline-group2     = "cron(00 03 ? * THU *)"
      update-ssm-agent-patchgroup1                = "cron(00 04 ? * THU *)"
      update-ssm-agent-patchgroup2                = "cron(00 04 ? * TUE *)"
      update-configuration-management-patchgroup1 = "cron(30 04 ? * THU *)"
      update-configuration-management-patchgroup2 = "cron(30 04 ? * TUE *)"
      update-configuration-management-daily       = "cron(00 05 ? * * *)"
    }
  }

  # the modernisation platform secret 'environment_management' can not be
  # accessed from EC2s. Create a copy as an SSM parameter with just
  # the relevant account ids.
  account_names_for_account_ids_ssm_parameter = distinct(flatten([
    var.options.enable_ec2_delius_dba_secrets_access ? ["delius-core-${var.environment.environment}"] : [],
    var.options.enable_ec2_delius_dba_secrets_access && contains(["development", "preproduction", "production"], var.environment.environment) ? ["delius-mis-${var.environment.environment}"] : [],
    var.options.enable_ec2_oracle_enterprise_managed_server ? ["hmpps-oem-${var.environment.environment}"] : [],
    var.options.enable_hmpps_domain && contains(["development", "test"], var.environment.environment) ? ["hmpps-domain-services-test"] : [],
    var.options.enable_hmpps_domain && contains(["preproduction", "production"], var.environment.environment) ? ["hmpps-domain-services-production"] : [],
  ]))

  # add a cloud watch windows SSM param if the file is present
  cloud_watch_windows_filename = "./templates/cloud_watch_windows.json"

  ssm_associations_filter = flatten([
    var.options.enable_ec2_ssm_agent_update ? ["AWS-UpdateSSMAgent-patchgroup1"] : [],
    var.options.enable_ec2_ssm_agent_update ? ["AWS-UpdateSSMAgent-patchgroup2"] : [],
    var.options.enable_ec2_self_provision ? ["ec2-configuration-management-windows-daily"] : [],
    var.options.enable_ec2_self_provision ? ["ec2-configuration-management-windows-patchgroup1"] : [],
    var.options.enable_ec2_self_provision ? ["ec2-configuration-management-windows-patchgroup2"] : [],
    var.options.enable_ec2_self_provision ? ["ec2-configuration-management-linux-daily"] : [],
    var.options.enable_ec2_self_provision ? ["ec2-configuration-management-linux-patchgroup1"] : [],
    var.options.enable_ec2_self_provision ? ["ec2-configuration-management-linux-patchgroup2"] : [],
  ])

  ssm_associations = {
    AWS-UpdateSSMAgent-patchgroup1 = {
      apply_only_at_cron_interval = true
      name                        = "AWS-UpdateSSMAgent"
      schedule_expression         = local.ssm_schedule_expressions[var.environment.environment].update-ssm-agent-patchgroup1
      targets = [
        { key = "tag:update-ssm-agent", values = ["patchgroup1"] },
      ]
    }
    AWS-UpdateSSMAgent-patchgroup2 = {
      apply_only_at_cron_interval = true
      name                        = "AWS-UpdateSSMAgent"
      schedule_expression         = local.ssm_schedule_expressions[var.environment.environment].update-ssm-agent-patchgroup2
      targets = [
        { key = "tag:update-ssm-agent", values = ["patchgroup2"] },
      ]
    }
    ec2-configuration-management-windows-daily = {
      apply_only_at_cron_interval = true
      name                        = "ec2-configuration-management-windows"
      parameters = {
        powershellScriptArgs = "@(\"-Patch\")"
      }
      schedule_expression = local.ssm_schedule_expressions[var.environment.environment].update-configuration-management-daily
      targets = [
        { key = "tag:update-configuration-management", values = ["daily"] },
        { key = "tag:os-type", values = ["Windows"] },
      ]
    }
    ec2-configuration-management-windows-patchgroup1 = {
      apply_only_at_cron_interval = true
      name                        = "ec2-configuration-management-windows"
      parameters = {
        powershellScriptArgs = "@(\"-Patch\")"
      }
      schedule_expression = local.ssm_schedule_expressions[var.environment.environment].update-configuration-management-patchgroup1
      targets = [
        { key = "tag:update-configuration-management", values = ["patchgroup1"] },
        { key = "tag:os-type", values = ["Windows"] },
      ]
    }
    ec2-configuration-management-windows-patchgroup2 = {
      apply_only_at_cron_interval = true
      name                        = "ec2-configuration-management-windows"
      parameters = {
        powershellScriptArgs = "@(\"-Patch\")"
      }
      schedule_expression = local.ssm_schedule_expressions[var.environment.environment].update-configuration-management-patchgroup2
      targets = [
        { key = "tag:update-configuration-management", values = ["patchgroup2"] },
        { key = "tag:os-type", values = ["Windows"] },
      ]
    }
    ec2-configuration-management-linux-daily = {
      apply_only_at_cron_interval = true
      name                        = "ec2-configuration-management-linux"
      schedule_expression         = local.ssm_schedule_expressions[var.environment.environment].update-configuration-management-daily
      targets = [
        { key = "tag:update-configuration-management", values = ["daily"] },
        { key = "tag:os-type", values = ["Linux"] },
      ]
    }
    ec2-configuration-management-linux-patchgroup1 = {
      apply_only_at_cron_interval = true
      name                        = "ec2-configuration-management-linux"
      schedule_expression         = local.ssm_schedule_expressions[var.environment.environment].update-configuration-management-patchgroup1
      targets = [
        { key = "tag:update-configuration-management", values = ["patchgroup1"] },
        { key = "tag:os-type", values = ["Linux"] },
      ]
    }
    ec2-configuration-management-linux-patchgroup2 = {
      apply_only_at_cron_interval = true
      name                        = "ec2-configuration-management-linux"
      schedule_expression         = local.ssm_schedule_expressions[var.environment.environment].update-configuration-management-patchgroup2
      targets = [
        { key = "tag:update-configuration-management", values = ["patchgroup2"] },
        { key = "tag:os-type", values = ["Linux"] },
      ]
    }
  }

  ssm_documents_filter = flatten([
    var.options.enable_hmpps_domain ? ["ec2-ad-join-windows"] : [],
    var.options.enable_hmpps_domain ? ["ec2-ad-leave-windows"] : [],
    var.options.enable_ec2_self_provision ? ["ec2-configuration-management-windows"] : [],
    var.options.enable_ec2_self_provision ? ["ec2-configuration-management-linux"] : [],
    var.options.enable_ec2_self_provision ? ["ec2-install-automation-tools-windows"] : [],
    var.options.enable_ec2_session_manager_cloudwatch_logs ? ["SSM-SessionManagerRunShell"] : [],
  ])

  ssm_documents_list = flatten([
    for document_type in ["Command", "Session"] : [
      for document_format in ["yaml", "json"] : [
        for item in fileset("${path.module}/ssm-documents/${document_type}", "*.${document_format}") : {
          key = trimsuffix(item, ".${document_format}")
          value = {
            document_type   = document_type
            document_format = upper(document_format)
            content         = file("${path.module}/ssm-documents/${document_type}/${item}")
          }
        }
      ]
    ]
  ])
  ssm_documents = { for item in local.ssm_documents_list : item.key => item.value }

  ssm_maintenance_window_run_commands = {
    "patch-manager-run-patch-baseline-group1" = {
      cutoff            = 1 # hour
      command_arn       = "AWS-RunPatchBaseline"
      description       = "Automated patching via AWS-RunPatchBaseline for instances with tag:patch-manager=group1"
      duration          = 3 # hours
      max_concurrency   = 1
      max_errors        = 1
      schedule          = local.ssm_schedule_expressions[var.environment.environment].patch-manager-run-patch-baseline-group1
      schedule_timezone = "Europe/London"
      run_command_parameters = {
        Operation    = ["Install"]
        RebootOption = ["RebootIfNeeded"]
      }
      targets_by_tag = {
        "Patch Group"        = ["patchgroup1"]
        "run-patch-baseline" = ["weekly"]
      }
    }
    "patch-manager-run-patch-baseline-group2" = {
      cutoff            = 1 # hour
      command_arn       = "AWS-RunPatchBaseline"
      description       = "Automated patching via AWS-RunPatchBaseline for instances with tag:patch-manager=group2"
      duration          = 3 # hours
      max_concurrency   = 1
      max_errors        = 1
      schedule          = local.ssm_schedule_expressions[var.environment.environment].patch-manager-run-patch-baseline-group2
      schedule_timezone = "Europe/London"
      run_command_parameters = {
        Operation    = ["Install"]
        RebootOption = ["RebootIfNeeded"]
      }
      targets_by_tag = {
        "Patch Group"        = ["patchgroup2"]
        "run-patch-baseline" = ["weekly"]
      }
    }
    "install-windows-definition-updates" = {
      cutoff            = 1 # hour
      command_arn       = "AWS-InstallWindowsUpdates"
      description       = "Automated Microsoft definition updates (antivirus etc) via AWS-InstallWindowsUpdates for instances with tag:os-type=Windows"
      duration          = 2 # hours
      max_concurrency   = 1
      max_errors        = 1
      schedule          = local.ssm_schedule_expressions[var.environment.environment].install-windows-definition-updates
      schedule_timezone = "Europe/London"
      run_command_parameters = {
        Action      = ["Install"]
        AllowReboot = ["False"]
        Categories  = ["DefinitionUpdates"]
      }
      targets_by_tag = {
        "os-type" = ["Windows"]
      }
    }
  }

  ssm_parameters_filter = flatten([
    length(local.account_names_for_account_ids_ssm_parameter) != 0 ? ["account"] : [],
    var.options.enable_ec2_cloud_watch_agent && fileexists(local.cloud_watch_windows_filename) ? ["cloud-watch-config"] : [],
    try(length(var.options.cloudwatch_metric_oam_links_ssm_parameters), 0) != 0 ? ["/oam"] : [],
    var.options.enable_xsiam_cloudwatch_integration || var.options.enable_xsiam_s3_integration ? ["/xsiam"] : [],
  ])

  ssm_parameters = {

    account = {
      postfix = "_"
      parameters = {
        ids = {
          description = "Selected modernisation platform AWS account IDs managed by baseline module"
          value = jsonencode({
            for key, value in var.environment.account_ids :
            key => value if contains(local.account_names_for_account_ids_ssm_parameter, key)
          })
        }
      }
    }

    "/oam" = {
      parameters = {
        for oam_link in coalesce(var.options.cloudwatch_metric_oam_links_ssm_parameters, []) : oam_link => {
          description = "oam sink_identifier to use in aws_oam_link resource"
        }
      }
    }

    "/xsiam" = {
      parameters = merge(
        var.options.enable_xsiam_cloudwatch_integration ? {
          http_endpoint_url = { description = "xsiam http endpoint url, e.g. https://xxx/logs/v1/aws, set outside of terraform" }
        } : {},
        var.options.enable_xsiam_s3_integration ? {
          iam_role_external_id = { description = "external id for IAM role, generated by terraform", uuid = true }
        } : {}
      )
    }

    cloud-watch-config = {
      postfix = "-"
      parameters = {
        windows = {
          description = "cloud watch agent config for windows managed by baseline module"
          file        = local.cloud_watch_windows_filename
          type        = "String"
          tier        = "Advanced"
        }
      }
    }

  }

  ssm_patch_baselines = {
    OracleLinuxPatchGroup1Baseline = {
      description              = "Apply security and bugfixes to Oracle Linux instances"
      operating_system         = "ORACLE_LINUX"
      patch_group              = "patchgroup1"
      rejected_patches         = ["*.i686"]
      rule1_approve_after_days = local.patch_baselines_approve_after_days[var.environment.environment].patchgroup1
      rule1_compliance_level   = "CRITICAL"
      rule1_patch_filters = {
        CLASSIFICATION = ["Security", "Bugfix"]
        PRODUCT        = ["*"]
        SEVERITY       = ["*"]
      }
    }
    OracleLinuxPatchGroup2Baseline = {
      description              = "Apply security and bugfixes to Oracle Linux instances"
      operating_system         = "ORACLE_LINUX"
      patch_group              = "patchgroup2"
      rejected_patches         = ["*.i686"]
      rule1_approve_after_days = local.patch_baselines_approve_after_days[var.environment.environment].patchgroup2
      rule1_compliance_level   = "CRITICAL"
      rule1_patch_filters = {
        CLASSIFICATION = ["Security", "Bugfix"]
        PRODUCT        = ["*"]
        SEVERITY       = ["*"]
      }
    }
    RedHatPatchGroup1Baseline = {
      description              = "Apply security and bugfixes to Redhat Enterprise Linux instances"
      operating_system         = "REDHAT_ENTERPRISE_LINUX"
      patch_group              = "patchgroup1"
      rejected_patches         = ["*.i686"]
      rule1_approve_after_days = local.patch_baselines_approve_after_days[var.environment.environment].patchgroup1
      rule1_compliance_level   = "CRITICAL"
      rule1_patch_filters = {
        CLASSIFICATION = ["Security", "Bugfix"] # Enhancement,Recommended,Newpackage
        PRODUCT        = ["*"]
        SEVERITY       = ["*"]
      }
    }
    RedHatPatchGroup2Baseline = {
      description              = "Apply security and bugfixes to Redhat Enterprise Linux instances"
      operating_system         = "REDHAT_ENTERPRISE_LINUX"
      patch_group              = "patchgroup2"
      rejected_patches         = ["*.i686"]
      rule1_approve_after_days = local.patch_baselines_approve_after_days[var.environment.environment].patchgroup2
      rule1_compliance_level   = "CRITICAL"
      rule1_patch_filters = {
        CLASSIFICATION = ["Security", "Bugfix"] # Enhancement,Recommended,Newpackage
        PRODUCT        = ["*"]
        SEVERITY       = ["*"]
      }
    }
    WindowsPatchGroup1Baseline = {
      # Emergency overrides to bypass the 13-day approval delay for Dec 2026 zero-days.
      # Safe to remove after Dec 23, 2026 (once standard Patch Tuesday rules catch up).
      approved_patches = [
        # Windows Server 2019
        "KB5143582", # Windows Server 2019 Dec 2026 OOB Cumulative Update (fixes CVE-2026-105519 & IIS2Bleed; supersedes KB5134640)
        "KB5137289", # .NET Framework 3.5 & 4.8 Dec 2026 Security Update (fixes NemesIIS / CVE-2026-142748)
        "KB5137290", # .NET Framework 3.5 & 4.7.2 Dec 2026 Security Update (fixes NemesIIS / CVE-2026-142748)
        "KB5139772", # .NET Framework 3.5 & 4.8 Dec 2026 Security Update (Windows Server 2019 variant)
        # Windows Server 2022
        "KB5143584", # Windows Server 2022 Dec 2026 OOB Cumulative Update (fixes CVE-2026-105519 & IIS2Bleed / CVE-2026-145705; supersedes KB5133464)
        "KB5137287", # .NET Framework 3.5 & 4.8 Dec 2026 Security Update (fixes NemesIIS / CVE-2026-142748)
        "KB5137284", # .NET Framework 3.5 & 4.8.1 Dec 2026 Security Update (fixes NemesIIS / CVE-2026-142748)
        "KB5139776", # .NET Framework 3.5 & 4.8 Dec 2026 Security Update (Windows Server 2022 variant)
      ]
      description              = "Apply security, bugfixes and service packs to Windows instances"
      operating_system         = "WINDOWS"
      patch_group              = "patchgroup1"
      rule1_approve_after_days = local.patch_baselines_approve_after_days[var.environment.environment].patchgroup1
      rule1_compliance_level   = "CRITICAL"
      rule1_patch_filters = {
        CLASSIFICATION = ["SecurityUpdates", "CriticalUpdates", "UpdateRollups", "ServicePacks", "Updates"] # DefinitionUpdates,Drivers,FeaturePacks,Tools,Upgrades
        MSRC_SEVERITY  = ["*"]
        PRODUCT        = ["*"]
      }
    }
    WindowsPatchGroup2Baseline = {
      # Emergency overrides to bypass the 13-day approval delay for Dec 2026 zero-days.
      # Safe to remove after Dec 23, 2026 (once standard Patch Tuesday rules catch up).
      approved_patches = [
        # Windows Server 2019
        "KB5143582", # Windows Server 2019 Dec 2026 OOB Cumulative Update (fixes CVE-2026-105519 & IIS2Bleed; supersedes KB5134640)
        "KB5137289", # .NET Framework 3.5 & 4.8 Dec 2026 Security Update (fixes NemesIIS / CVE-2026-142748)
        "KB5137290", # .NET Framework 3.5 & 4.7.2 Dec 2026 Security Update (fixes NemesIIS / CVE-2026-142748)
        "KB5139772", # .NET Framework 3.5 & 4.8 Dec 2026 Security Update (Windows Server 2019 variant)
        # Windows Server 2022
        "KB5143584", # Windows Server 2022 Dec 2026 OOB Cumulative Update (fixes CVE-2026-105519 & IIS2Bleed / CVE-2026-145705; supersedes KB5133464)
        "KB5137287", # .NET Framework 3.5 & 4.8 Dec 2026 Security Update (fixes NemesIIS / CVE-2026-142748)
        "KB5137284", # .NET Framework 3.5 & 4.8.1 Dec 2026 Security Update (fixes NemesIIS / CVE-2026-142748)
        "KB5139776", # .NET Framework 3.5 & 4.8 Dec 2026 Security Update (Windows Server 2022 variant)
      ]
      description              = "Apply security, bugfixes and service packs to Windows instances"
      operating_system         = "WINDOWS"
      patch_group              = "patchgroup2"
      rule1_approve_after_days = local.patch_baselines_approve_after_days[var.environment.environment].patchgroup2
      rule1_compliance_level   = "CRITICAL"
      rule1_patch_filters = {
        CLASSIFICATION = ["SecurityUpdates", "CriticalUpdates", "UpdateRollups", "ServicePacks", "Updates"] # DefinitionUpdates,Drivers,FeaturePacks,Tools,Upgrades
        MSRC_SEVERITY  = ["*"]
        PRODUCT        = ["*"]
      }
    }
  }
}
