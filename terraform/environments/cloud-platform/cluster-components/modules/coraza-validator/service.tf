resource "kubectl_manifest" "service" {
  yaml_body = templatefile(
    "${path.module}/templates/service.yaml",
    {
      name         = var.name
      namespace    = var.namespace
      service_port = local.service_port
    }
  )
}