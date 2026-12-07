resource "aws_appautoscaling_target" "vcms" {
  max_capacity       = local.app_config.autoscaling_max_capacity
  min_capacity       = local.app_config.desired_count
  resource_id        = "service/${module.ecs.ecs_cluster_name}/vcms-${local.environment}"
  scalable_dimension = "ecs:service:DesiredCount"
  service_namespace  = "ecs"

  depends_on = [module.ecs_service]

  tags = local.tags
}

resource "aws_appautoscaling_policy" "vcms" {
  name               = "vcms-${local.environment}-autoscaling-policy"
  policy_type        = "TargetTrackingScaling"
  resource_id        = aws_appautoscaling_target.vcms.resource_id
  scalable_dimension = aws_appautoscaling_target.vcms.scalable_dimension
  service_namespace  = aws_appautoscaling_target.vcms.service_namespace

  target_tracking_scaling_policy_configuration {
    predefined_metric_specification {
      predefined_metric_type = "ECSServiceAverageCPUUtilization"
    }

    target_value       = local.app_config.autoscaling_cpu_target
    scale_in_cooldown  = local.app_config.autoscaling_scale_in_cooldown
    scale_out_cooldown = local.app_config.autoscaling_scale_out_cooldown
  }

  depends_on = [aws_appautoscaling_target.vcms]
}
