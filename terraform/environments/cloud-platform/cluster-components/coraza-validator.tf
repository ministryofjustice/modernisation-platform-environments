# Deploy cluster-wide Coraza WAF admission validation.
#
# Reject invalid WAF configurations before they reach
# the shared Envoy Gateway data plane.
module "coraza_validator" {
  source = "github.com/ministryofjustice/container-platform-terraform-coraza-validator?ref=f1e50f8af1060cfa29fca04e74ef1760ab14f145"

  namespace = "envoy-gateway-system"

  # Single multi-architecture image containing the admission
  # webhook, compilation worker and standalone validation CLI.
  image = "kytruong098/coraza-admission-webhook:0.3.3"

  # Maintain availability during rolling upgrades
  # and voluntary node disruptions.
  replicas = 2

  # Reuse the CP-managed WAF configuration.
  coraza_cp_configmap_name = "coraza-cp-config"

  # Resources for the lightweight HTTPS admission server.
  resources = {
    requests = {
      cpu    = "50m"
      memory = "64Mi"
    }

    limits = {
      cpu    = "250m"
      memory = "128Mi"
    }
  }

  # Resources for Composer and Coraza compilation.
  worker_resources = {
    requests = {
      cpu    = "100m"
      memory = "128Mi"
    }

    limits = {
      cpu    = "1"
      memory = "512Mi"
    }
  }

  # The Gateway API module provides the namespace and
  # CP-managed Coraza configuration required by the validator.
  depends_on = [
    module.gateway_api
  ]
}