locals {
  pdc_rotation_interval_days = 90
  pdc_token_grace_days       = 7

  # The reconciler, not Terraform, owns these native rotation schedules once the agents connect.
  gc_pdc_enrolment_accounts = {
    for name, id in local.gc_pdc_accounts : name => id
    if try(local.environment_configuration_gc.pdc_token_rotator.bootstrap_enabled, false)
  }

  pdc_token_lifetime_days = local.pdc_rotation_interval_days + local.pdc_token_grace_days

  gc_pdc_rotator_role_name = "grafana-pdc-token-rotator"

  gc_pdc_rotation_tags = {
    for account_name, account_id in local.gc_pdc_accounts : account_name => merge(
      {
        "pdc:bootstrap"              = "true"
        "pdc:rotation-interval-days" = tostring(local.pdc_rotation_interval_days)
        "pdc:tenant-account-id"      = account_id
        "pdc:access-policy-id"       = grafana_cloud_private_data_source_connect_network.account[account_name].pdc_network_id
        "pdc:region"                 = grafana_cloud_private_data_source_connect_network.account[account_name].region
        "pdc:stack-id"               = grafana_cloud_stack.observability_platform.id
        "pdc:token-ttl-seconds"      = tostring(local.pdc_token_lifetime_days * 24 * 60 * 60)
        "pdc:ecs-region"             = data.aws_region.current.name
        "pdc:ecs-cluster"            = "grafana-pdc-agent"
        "pdc:ecs-service"            = "grafana-pdc-agent"
      },
      length(local.gc_pdc_rotator_deployments) > 0 ? {
        "pdc:rotator-stack-id" = grafana_cloud_stack.observability_platform.id
      } : {}
    )
  }
}
