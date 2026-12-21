resource "kubectl_manifest" "deployment" {
  yaml_body = templatefile(
    "${path.module}/templates/deployment.yaml",
    {
      name                     = var.name
      namespace                = var.namespace
      image                    = var.image
      replicas                 = var.replicas
      container_port           = local.container_port
      resources                = var.resources
      worker_resources         = var.worker_resources
      tls_secret_name          = local.tls_secret_name
      coraza_cp_configmap_name = var.coraza_cp_configmap_name
      coraza_cp_mount_path     = local.coraza_cp_mount_path
    }
  )

  # Wait until both containers have initialised successfully.
  wait_for_rollout = true

  # The admission server requires the serving certificate
  # provisioned by cert-manager.
  depends_on = [
    kubectl_manifest.serving_certificate
  ]
}