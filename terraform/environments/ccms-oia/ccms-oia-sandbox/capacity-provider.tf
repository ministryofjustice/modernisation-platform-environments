# Capacity Providers

resource "aws_ecs_capacity_provider" "capacity_provider_main" {
  count = local.is-development ? 1 : 0
  name  = "${local.first_cluster_name}-capacity-provider"

  auto_scaling_group_provider {
    auto_scaling_group_arn         = aws_autoscaling_group.main_cluster_scaling_group[0].arn
    managed_termination_protection = "ENABLED"

    # Lets ECS automatically scale the ASG out (up to ec2_max_size) when
    # it needs extra instance capacity to place the new task revision
    # alongside the old one during a rolling deployment, then scale back in
    # once the deployment completes. Without this, ec2_min_size/
    # ec2_max_size are only static bounds - nothing actually triggers a
    # scale-out event, so rolling deployments stall when there is no spare
    # capacity.
    managed_scaling {
      status                    = "ENABLED"
      target_capacity           = 100
      minimum_scaling_step_size = 1
      maximum_scaling_step_size = 1
    }
  }

  tags = merge(local.tags,
    { Name = lower(format("%s-%s-cp", local.first_cluster_name, local.environment)) }
  )
}

moved {
  from = aws_ecs_capacity_provider.capacity_provider_additional
  to   = aws_ecs_capacity_provider.capacity_provider_additional[0]
}

resource "aws_ecs_capacity_provider" "capacity_provider_additional" {
  count = local.is-development ? 1 : 0
  name  = "${local.second_cluster_name}-capacity-provider"

  auto_scaling_group_provider {
    auto_scaling_group_arn         = aws_autoscaling_group.additional_cluster_scaling_group[0].arn
    managed_termination_protection = "ENABLED"

    # Lets ECS automatically scale the ASG out (up to ec2_max_size) when
    # it needs extra instance capacity to place the new task revision
    # alongside the old one during a rolling deployment, then scale back in
    # once the deployment completes. Without this, ec2_min_size/
    # ec2_max_size are only static bounds - nothing actually triggers a
    # scale-out event, so rolling deployments stall when there is no spare
    # capacity.
    managed_scaling {
      status                    = "ENABLED"
      target_capacity           = 100
      minimum_scaling_step_size = 1
      maximum_scaling_step_size = 1
    }
  }

  tags = merge(local.tags,
    { Name = lower(format("%s-%s-cp", local.second_cluster_name, local.environment)) }
  )
}
