# Creation only. The existing stack key is runtime authentication, never a
# terraform_data input. The new reader credentials never reach Terraform.
resource "terraform_data" "gc_cp3_reader" {
  for_each = local.gc_cp3_sources

  provisioner "local-exec" {
    interpreter = ["python3", "${path.module}/contrib/bootstrap-cp3-grafana.py"]
    command     = "reader"
    environment = {
      GRAFANA_STACK_AUTH   = grafana_cloud_stack_service_account_token.terraform.key
      TERRAFORM_SECRET_ARN = aws_secretsmanager_secret.grafana_cloud_access_policy_token.arn
      READER_POLICY_ID     = grafana_cloud_access_policy.cp3_read[each.key].policy_id
      READER_REGION        = grafana_cloud_access_policy.cp3_read[each.key].region
      READER_UID           = each.key
      READER_USER          = grafana_data_source.cp3[each.key].basic_auth_username
      READER_URL           = grafana_data_source.cp3[each.key].url
    }
  }

  depends_on = [
    grafana_data_source_permission.cp3_admin,
    grafana_data_source_permission.cp3_query,
    data.http.gc_cp3_prometheus,
    data.http.gc_cp3_rules,
    data.http.gc_cp3_access,
  ]
}

# A later source update must not silently disconnect a reader or trigger reissuance.
data "http" "gc_cp3_connected" {
  for_each = local.gc_cp3_sources

  url             = "${local.gc_cp3_api}/datasources/uid/${each.key}"
  request_headers = local.gc_cp3_headers
  depends_on      = [terraform_data.gc_cp3_reader, grafana_data_source.cp3]

  lifecycle {
    postcondition {
      condition     = self.status_code == 200 && try(jsondecode(self.response_body).secureJsonFields.basicAuthPassword, false) == true
      error_message = "The ${each.key} reader is disconnected. Reconcile the existing credential; do not rerun first issuance to rotate."
    }
  }
}
