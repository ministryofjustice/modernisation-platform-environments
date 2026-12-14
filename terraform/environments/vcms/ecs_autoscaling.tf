resource "aws_appautoscaling_target" "vcms" {
  for_each = length(local.app_config.vcms_autoscaling_configurations.policies) > 0 ? {
    vcms = local.app_config.vcms_autoscaling_configurations
  } : {}

  max_capacity       = each.value.max_capacity
  min_capacity       = local.app_config.desired_count
  resource_id        = "service/vcms-${local.environment}-cluster/vcms-${local.environment}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"

  depends_on = [module.ecs_service]

  tags = local.tags
}

resource "aws_appautoscaling_policy" "vcms" {
  for_each = local.app_config.vcms_autoscaling_configurations.policies

  name               = "vcms-${local.environment}-${each.key}-autoscaling-policy"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.vcms["vcms"].resource_id
  scalable_dimension = aws_appautoscaling_target.vcms["vcms"].scalable_dimension
  service_namespace  = aws_appautoscaling_target.vcms["vcms"].service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = each.value.predefined_metric_type
    }

    target_value       = each.value.target_value
    scale_in_cooldown  = each.value.scale_in_cooldown
    scale_out_cooldown = each.value.scale_out_cooldown
  }

  depends_on = [aws_appautoscaling_target.vcms]
}
