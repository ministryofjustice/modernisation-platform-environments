# ECS Cluster
resource "aws_ecs_cluster" "main" {
  name = local.first_cluster_name

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_ecs_cluster" "additional" {
  name = local.second_cluster_name

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_ecs_cluster_capacity_providers" "main" {
  cluster_name       = aws_ecs_cluster.main.name
  capacity_providers = [aws_ecs_capacity_provider.capacity_provider_main.name]
}

moved {
  from = aws_ecs_cluster_capacity_providers.additional
  to   = aws_ecs_cluster_capacity_providers.additional[0]
}

resource "aws_ecs_cluster_capacity_providers" "additional" {
  count              = local.is-development ? 1 : 0
  cluster_name       = aws_ecs_cluster.additional.name
  capacity_providers = [aws_ecs_capacity_provider.capacity_provider_additional[0].name]
}
