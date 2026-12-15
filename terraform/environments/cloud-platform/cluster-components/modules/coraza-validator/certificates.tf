# Bootstrap the certificate authority.
resource "kubectl_manifest" "selfsigned_issuer" {
  yaml_body = templatefile(
    "${path.module}/templates/selfsigned-issuer.yaml",
    {
      name      = local.selfsigned_issuer_name
      namespace = var.namespace
    }
  )
}

# Generate the CA certificate and corresponding Secret.
resource "kubectl_manifest" "ca_certificate" {
  yaml_body = templatefile(
    "${path.module}/templates/ca-certificate.yaml",
    {
      name        = local.ca_name
      namespace   = var.namespace
      secret_name = local.ca_name
      issuer_name = local.selfsigned_issuer_name
    }
  )

  depends_on = [
    kubectl_manifest.selfsigned_issuer
  ]
}

# Create an Issuer backed by the generated CA.
resource "kubectl_manifest" "ca_issuer" {
  yaml_body = templatefile(
    "${path.module}/templates/ca-issuer.yaml",
    {
      name           = local.ca_name
      namespace      = var.namespace
      ca_secret_name = local.ca_name
    }
  )

  depends_on = [
    kubectl_manifest.ca_certificate
  ]
}

# Issue the serving certificate used by the HTTPS admission server.
resource "kubectl_manifest" "serving_certificate" {
  yaml_body = templatefile(
    "${path.module}/templates/serving-certificate.yaml",
    {
      name             = var.name
      namespace        = var.namespace
      secret_name      = local.tls_secret_name
      issuer_name      = local.ca_name
      service_dns_name = local.service_dns_name
    }
  )

  depends_on = [
    kubectl_manifest.ca_issuer
  ]
}