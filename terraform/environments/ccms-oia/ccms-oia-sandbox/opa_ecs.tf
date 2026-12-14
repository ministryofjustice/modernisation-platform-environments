
# # ECS Cluster
# resource "aws_ecs_cluster" "main" {
#   name = "${local.application_name}-cluster"

#   setting {
#     name  = "containerInsights"
#     value = "enabled"
#   }
# }

# resource "aws_ecs_cluster_capacity_providers" "main" {
#   cluster_name       = aws_ecs_cluster.main.name
#   capacity_providers = [aws_ecs_capacity_provider.capacity_provider.name]
# }

# ECS Task Definition

resource "aws_ecs_task_definition" "opahub" {
  count                    = local.is-development ? 1 : 0
  family                   = "${local.opa_app_name}-task"
  execution_role_arn       = aws_iam_role.ecs_task_execution_role[0].arn
  network_mode             = "awsvpc"
  requires_compatibilities = ["EC2"]

  cpu    = local.application_data.accounts[local.environment].opa_container_cpu
  memory = local.application_data.accounts[local.environment].opa_container_memory

  # volume {
  #   name = "opa_volume"
  #   efs_volume_configuration {
  #     file_system_id = aws_efs_file_system.oia-storage.id
  #   }
  # }


  container_definitions = templatefile(
    "${path.module}/templates/task_definition_opahub.json.tpl",
    {
      app_name            = local.opa_app_name
      app_image           = local.application_data.accounts[local.environment].opa_app_image
      server_port         = local.application_data.accounts[local.environment].opa_server_port
      ssl_port            = local.application_data.accounts[local.environment].opa_ssl_port
      health_check_port   = local.application_data.accounts[local.environment].opa_health_check_port
      aws_region          = local.application_data.accounts[local.environment].aws_region
      container_version   = local.application_data.accounts[local.environment].opa_container_version
      opahub_password     = "${aws_secretsmanager_secret.opahub_secrets[0].arn}:opahub_password::"
      db_host             = aws_db_instance.opahub_db[0].endpoint
      db_user             = "${aws_secretsmanager_secret.opahub_secrets[0].arn}:db_user::"
      db_password         = "${aws_secretsmanager_secret.opahub_secrets[0].arn}:db_password::"
      wl_user             = "${aws_secretsmanager_secret.opahub_secrets[0].arn}:wl_user::"
      wl_password         = "${aws_secretsmanager_secret.opahub_secrets[0].arn}:wl_password::"
      wl_mem_args         = local.application_data.accounts[local.environment].wl_mem_args
      secret_key          = "${aws_secretsmanager_secret.opahub_secrets[0].arn}:secret_key::"
      keystore_password   = "${aws_secretsmanager_secret.opahub_secrets[0].arn}:keystore_password::"
      truststore_password = "${aws_secretsmanager_secret.opahub_secrets[0].arn}:truststore_password::"
      create_database     = local.application_data.accounts[local.environment].create_database
    }
  )

  tags = merge(local.tags,
    { Name = lower(format("%s-%s-task", local.opa_app_name, local.environment)) }
  )
}

# ECS Service
resource "aws_ecs_service" "opahub" {
  count           = local.is-development ? 1 : 0
  name            = local.opa_app_name
  cluster         = aws_ecs_cluster.main[0].id
  task_definition = aws_ecs_task_definition.opahub[0].arn
  desired_count   = local.application_data.accounts[local.environment].opa_app_count


  # Required by the AWS provider whenever capacity_provider_strategy is
  # added/changed on an existing service (here: switching from launch_type
  # to capacity_provider_strategy), so the change is applied via a fresh
  # deployment rather than an in-place update.
  force_new_deployment = true

  # Use the cluster's capacity provider (with managed scaling enabled)
  # instead of a bare EC2 launch type, so ECS can grow the ASG automatically
  # to provide extra instance capacity for rolling deployments instead of
  # stalling with "insufficient resources" because there is no room to place
  # the new task revision alongside the old one.
  capacity_provider_strategy {
    capacity_provider = aws_ecs_capacity_provider.capacity_provider_main[0].name
    weight            = 1
    base              = 1
  }

  health_check_grace_period_seconds = 120

  lifecycle {
    ignore_changes = [
      task_definition
    ]
  }

  ordered_placement_strategy {
    field = "attribute:ecs.availability-zone"
    type  = "spread"
  }

  network_configuration {
    security_groups = [aws_security_group.ecs_tasks_opa[0].id]
    subnets         = data.aws_subnets.shared-private[0].ids
  }

  load_balancer {
    target_group_arn = aws_lb_target_group.opahub_ssl_target_group[0].id
    container_name   = "${local.opa_app_name}-container"
    container_port   = local.application_data.accounts[local.environment].opa_ssl_port
  }

  # load_balancer {
  #   target_group_arn = aws_lb_target_group.opahub_target_group.id
  #   container_name   = "${local.opa_app_name}-container"
  #   container_port   = local.application_data.accounts[local.environment].opa_server_port
  # }

  depends_on = [
    aws_lb_listener.opahub_listener,
    aws_iam_role_policy_attachment.ecs_task_execution_role,
    aws_autoscaling_group.main_cluster_scaling_group
  ]
}
