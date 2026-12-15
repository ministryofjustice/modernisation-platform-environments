# Gateway resources (Gateway, GatewayClass, ListenerSet, etc)
module "gateway_api" {
  source = "github.com/ministryofjustice/container-platform-terraform-gateway-api?ref=b7411cfd98d876a597eee243c4d37dd7b5c8180f" #1.5.1

  lb_name_prefix      = local.workspace_slug
  cluster_base_domain = local.cluster_domain

  gateway_name         = "default"
  envoy_proxy_replicas = 3

  enable_owasp = true
}

# Deploy the Coraza admission validator alongside Envoy Gateway.
#
# The validator reuses Composer's existing WAF construction logic
# to reject invalid application-specific WAF configurations before
# they reach the shared Gateway.
module "coraza_validator" {
  source = "./modules/coraza-validator"

  namespace = "envoy-gateway-system"

  # Consume an already built and tested container image.
  # Terraform is responsible for deployment, not image building.
  image = "kytruong098/coraza-admission-webhook:0.2.0"

  replicas = 2

  # Reuse the existing Gateway-managed Coraza configuration.
  coraza_cp_configmap_name = "coraza-cp-config"

  # Fresh installation: deploy the validator infrastructure
  # before registering fail-closed admission validation.
  webhook_enabled = true

  webhook_failure_policy  = "Fail"
  webhook_timeout_seconds = 5

  # Initially use a selector that matches no namespaces.
  # This allows CA injection to complete before admission
  # validation is activated.
  namespace_selector = {
    coraza-validation = "enabled"
  }

  resources = {
    requests = {
      cpu    = "100m"
      memory = "128Mi"
    }

    limits = {
      cpu    = "1"
      memory = "512Mi"
    }
  }

  pod_disruption_budget_enabled = true
}
