locals {
  # Internal HTTPS listener used by the Go admission server.
  container_port = 8443
  service_port   = 443

  # Must match the Include path used by application WAF policies
  # and the configuration mounted into the Envoy data plane.
  coraza_cp_mount_path = "/etc/coraza/cp"

  # TLS resource names.
  selfsigned_issuer_name = "${var.name}-selfsigned"
  ca_name                = "${var.name}-ca"
  tls_secret_name        = "${var.name}-tls"

  # Kubernetes validates the webhook certificate against
  # the internal Service DNS name.
  service_dns_name = "${var.name}.${var.namespace}.svc"

  webhook_name = "${var.name}.container-platform.service.justice.gov.uk"
}