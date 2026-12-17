resource "kubectl_manifest" "pdb" {
  # Avoid blocking voluntary eviction of a single replica.
  count = var.pod_disruption_budget_enabled && var.replicas > 1 ? 1 : 0

  yaml_body = templatefile(
    "${path.module}/templates/pdb.yaml",
    {
      name      = var.name
      namespace = var.namespace
    }
  )
}