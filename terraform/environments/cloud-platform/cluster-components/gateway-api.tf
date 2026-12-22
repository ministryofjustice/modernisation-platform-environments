# Gateway resources (Gateway, GatewayClass, ListenerSet, etc)
module "gateway_api" {
  source = "github.com/ministryofjustice/container-platform-terraform-gateway-api?ref=b7411cfd98d876a597eee243c4d37dd7b5c8180f" #1.5.1

  lb_name_prefix      = local.workspace_slug
  cluster_base_domain = local.cluster_domain

  gateway_name         = "default"
  envoy_proxy_replicas = 3

  enable_owasp = true
}

# # Deploy the Coraza admission webhook and compilation worker
# # using a single versioned container image.
# module "coraza_validator" {
#   source = "./modules/coraza-validator"

#   namespace = "envoy-gateway-system"

#   # Shared image containing the webhook, worker and CLI.
#   image = "kytruong098/coraza-admission-webhook:0.3.3"

#   replicas = 2

#   # Reuse the existing Gateway-managed CP configuration.
#   coraza_cp_configmap_name = "coraza-cp-config"

#   webhook_enabled         = true
#   webhook_failure_policy  = "Fail"
#   webhook_timeout_seconds = 5

#   # Restrict validation to selected development namespaces.
#   namespace_selector = {
#     coraza-validation = "enabled"
#   }

#   # Resources for the lightweight HTTPS admission server.
#   resources = {
#     requests = {
#       cpu    = "50m"
#       memory = "64Mi"
#     }

#     limits = {
#       cpu    = "250m"
#       memory = "128Mi"
#     }
#   }

#   # Resources for Composer and Coraza compilation.
#   worker_resources = {
#     requests = {
#       cpu    = "100m"
#       memory = "128Mi"
#     }

#     limits = {
#       cpu    = "1"
#       memory = "512Mi"
#     }
#   }

#   pod_disruption_budget_enabled = true

#   # The Gateway API module provides the namespace and
#   # CP-managed Coraza configuration.
#   depends_on = [
#     module.gateway_api
#   ]
# }