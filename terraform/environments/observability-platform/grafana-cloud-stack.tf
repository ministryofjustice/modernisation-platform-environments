resource "grafana_cloud_stack" "observability_platform" {
  provider = grafana.cloud

  name        = "mojobservability${local.environment}"
  slug        = "mojobservability${local.environment}"
  region_slug = "prod-gb-south-1"
  description = "Modernisation Platform observability - ${local.environment}"

  labels = {
    environment = local.environment
    application = local.application_name
  }

  lifecycle {
    prevent_destroy = true
  }
}

output "grafana_cloud_stack" {
  description = "Grafana Cloud stack managed by this environment's Terraform workspace."
  value = {
    id          = grafana_cloud_stack.observability_platform.id
    slug        = grafana_cloud_stack.observability_platform.slug
    url         = grafana_cloud_stack.observability_platform.url
    region_slug = grafana_cloud_stack.observability_platform.region_slug
  }
}

# Service account used by the grafana.stack and grafana.git-sync providers (providers.tf) to manage resources inside this
# environment's Grafana Cloud stack (data sources, folders, dashboards). The grafana.cloud provider
# only manages Cloud account resources such as stacks, plugins and access policies.

resource "grafana_cloud_stack_service_account" "terraform" {
  provider = grafana.cloud

  stack_slug  = grafana_cloud_stack.observability_platform.slug
  name        = "terraform"
  role        = "Admin"
  is_disabled = false
}

resource "grafana_cloud_stack_service_account_token" "terraform" {
  provider = grafana.cloud

  stack_slug         = grafana_cloud_stack.observability_platform.slug
  service_account_id = grafana_cloud_stack_service_account.terraform.id
  name               = "terraform"
}
