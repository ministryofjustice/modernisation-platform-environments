# CP3 app namespaces deny ingress by default (app-baseline). Admit only the
# collector that scrapes annotated pods, and only to a container port named
# metrics. OTLP push needs no change: it is egress from the application.
# Fields: aws/amazon-network-policy-controller-k8s api/v1alpha1/clusternetworkpolicy_types.go.
resource "kubernetes_manifest" "alloy_app_metrics" {
  count = local.alloy_metrics ? 1 : 0

  manifest = {
    apiVersion = "networking.k8s.aws/v1alpha1"
    kind       = "ClusterNetworkPolicy"
    metadata   = { name = "grafana-alloy-app-metrics" }
    spec = {
      # Admin tier is evaluated before namespace NetworkPolicies, so the
      # app-baseline default deny does not block these scrapes.
      # The priority is provisional: Cloud Platform to confirm.
      tier     = "Admin"
      priority = 100
      subject = {
        namespaces = { matchLabels = { "container-platform/managed-by" = "app-baseline" } }
      }
      ingress = [{
        name   = "grafana-alloy-metrics"
        action = "Accept"
        from = [{
          pods = {
            namespaceSelector = { matchLabels = { "kubernetes.io/metadata.name" = local.alloy_name } }
            podSelector       = { matchLabels = local.alloy_cluster_labels }
          }
        }]
        ports = [{ namedPort = "metrics" }]
      }]
    }
  }

  depends_on = [helm_release.alloy]
}
