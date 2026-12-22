# Observability Platform tenant, to test Grafana Cloud and PDC against the development stack.
# The PDC agent's token secret is created in observability-platform-development, so apply that first.
locals {
  # CloudWatch metric streams trial, from observability-platform-development's `grafana_cloud_metric_streams`
  # output. The ingest URL is derived from the stack's Prometheus remote write endpoint
  # (prometheus-prod-55-prod-gb-south-1.grafana.net) as https://aws-metric-streams-<Mimir cell ID>.<domain>/aws-metrics/api/v1/push
  metric_streams_ingest_url            = "https://aws-metric-streams-prod-55.grafana.net/aws-metrics/api/v1/push"
  metric_streams_access_key_secret_arn = "arn:aws:secretsmanager:eu-west-2:915524366300:secret:grafana-cloud/metric-streams/236861075084-v2-Rj8uMf"
}

module "observability_platform_tenant" {
  # Only the development workspace exists for this account
  count = local.is-development ? 1 : 0

  source = "github.com/ministryofjustice/terraform-aws-observability-platform-tenant?ref=a95fa2881dc6f87b7c4bd3c0b3d2a2c4955fe41f" # terraform-aws-observability-platform-tenant#138, development trial of metric streams (unreleased)

  observability_platform_account_id = local.environment_management.account_ids["observability-platform-development"]

  grafana_cloud = {
    stack = "development"
    pdc_agent = {
      # Opt in, matching pdc_enabled in Observability Platform's Grafana Cloud tenant configuration
      enabled = true
      # The test HTTPS server in network-test-infra.tf. Its subnet's CIDR is known at plan time, unlike its private IP
      allowed_targets = [
        { cidr_block = data.aws_subnet.private_subnets_a.cidr_block, port = 443 },
      ]
    }
    # Opt in, matching metric_streams_enabled in Observability Platform's Grafana Cloud tenant configuration
    metric_streams = {
      enabled               = local.metric_streams_ingest_url != null && local.metric_streams_access_key_secret_arn != null
      ingest_url            = local.metric_streams_ingest_url
      access_key_secret_arn = local.metric_streams_access_key_secret_arn
      include_namespaces    = ["AWS/Lambda", "AWS/ECS"]
    }
  }

  tags = local.tags
}
