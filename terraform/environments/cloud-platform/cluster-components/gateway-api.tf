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
# Reuse Composer's existing WAF construction logic to reject
# invalid application-specific WAF configurations before they
# reach the shared Gateway.
module "coraza_validator" {
  source = "./modules/coraza-validator"

  namespace = "envoy-gateway-system"

  # Consume a pre-built, versioned validator image.
  image = "kytruong098/coraza-admission-webhook:0.2.1"

  # Provide redundancy for admission validation.
  replicas = 2

  # Reuse the existing Gateway-managed Coraza configuration
  # to maintain configuration parity with the Envoy data plane.
  coraza_cp_configmap_name = "coraza-cp-config"

  # Register the Kubernetes validating admission webhook.
  webhook_enabled = true

  # Reject matching requests when validation cannot be performed.
  # This prevents unvalidated WAF policies reaching Envoy.
  webhook_failure_policy  = "Fail"
  webhook_timeout_seconds = 5

  # Restrict admission validation to selected namespaces
  # during the development rollout.
  namespace_selector = {
    coraza-validation = "enabled"
  }

  # Initial resource allocation based on the POC.
  # Review following compilation performance testing.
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

  # Maintain availability during voluntary node disruptions.
  pod_disruption_budget_enabled = true

  # The Gateway API module provides the namespace and
  # CP-managed Coraza configuration required by the validator.
  depends_on = [
    module.gateway_api
  ]
}
