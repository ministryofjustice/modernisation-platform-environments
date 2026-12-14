# ECS Cluster
resource "aws_ecs_cluster" "main" {
  count = local.is-development ? 1 : 0
  name  = local.first_cluster_name

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_ecs_cluster" "additional" {
  count = local.is-development ? 1 : 0
  name  = local.second_cluster_name

  setting {
    name  = "containerInsights"
    value = "enabled"
  }
}

resource "aws_ecs_cluster_capacity_providers" "main" {
  count              = local.is-development ? 1 : 0
  cluster_name       = aws_ecs_cluster.main[0].name
  capacity_providers = [aws_ecs_capacity_provider.capacity_provider_main[0].name]
}

moved {
  from = aws_ecs_cluster_capacity_providers.additional
  to   = aws_ecs_cluster_capacity_providers.additional[0]
}

resource "aws_ecs_cluster_capacity_providers" "additional" {
  count              = local.is-development ? 1 : 0
  cluster_name       = aws_ecs_cluster.additional[0].name
  capacity_providers = [aws_ecs_capacity_provider.capacity_provider_additional[0].name]
}
