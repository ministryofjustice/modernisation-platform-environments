# Creation only. The existing stack service-account key is runtime authentication,
# never an input to terraform_data. The new reader token never reaches Terraform.
resource "terraform_data" "gc_loki_bootstrap" {
  count = local.gc_loki_enabled ? 1 : 0

  provisioner "local-exec" {
    interpreter = ["python3", "${path.module}/contrib/bootstrap-cp3-grafana.py"]
    command     = "loki-reader"
    environment = {
      GRAFANA_STACK_AUTH   = grafana_cloud_stack_service_account_token.terraform.key
      TERRAFORM_SECRET_ARN = aws_secretsmanager_secret.grafana_cloud_access_policy_token.arn
      READER_POLICY_ID     = grafana_cloud_access_policy.loki_read[0].policy_id
      READER_REGION        = grafana_cloud_access_policy.loki_read[0].region
      LOKI_USER            = grafana_data_source.loki[0].basic_auth_username
      LOKI_URL             = grafana_data_source.loki[0].url
    }
  }

  depends_on = [
    grafana_data_source_permission.loki_admin,
    grafana_data_source_permission.loki_query,
    data.http.gc_loki_rules,
    data.http.gc_loki_access,
  ]
}

# A later source update must not silently disconnect the reader or trigger reissuance.
data "http" "gc_loki_connected" {
  count = local.gc_loki_enabled ? 1 : 0

  url             = "${local.gc_loki_api}/datasources/uid/${local.gc_loki_uid}"
  request_headers = local.gc_loki_headers
  depends_on      = [terraform_data.gc_loki_bootstrap, grafana_data_source.loki]

  lifecycle {
    postcondition {
      condition     = self.status_code == 200 && try(jsondecode(self.response_body).secureJsonFields.basicAuthPassword, false) == true
      error_message = "The cp3-logs reader is disconnected. Reconcile the existing credential; do not rerun first issuance to rotate."
    }
  }
}
