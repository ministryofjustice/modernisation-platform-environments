resource "grafana_cloud_access_policy_rotating_token" "cp3_read" {
  for_each = local.gc_cp3_existing_uids
  provider = grafana.cloud

  access_policy_id      = grafana_cloud_access_policy.cp3_read[each.key].policy_id
  region                = grafana_cloud_access_policy.cp3_read[each.key].region
  name_prefix           = grafana_cloud_access_policy.cp3_read[each.key].name
  expire_after          = local.gc_cp3_token_lifetime
  early_rotation_window = local.gc_cp3_rotation_window
  delete_on_destroy     = false
}

# Grafana never returns the password itself. Check that each update retained it.
data "http" "gc_cp3_connected" {
  for_each = local.gc_cp3_existing_uids

  url             = "${local.gc_cp3_api}/datasources/uid/${each.key}"
  request_headers = local.gc_cp3_headers
  depends_on      = [grafana_data_source.cp3]

  lifecycle {
    postcondition {
      condition     = self.status_code == 200 && try(jsondecode(self.response_body).secureJsonFields.basicAuthPassword, false) == true
      error_message = "The ${each.key} reader is disconnected. Check the source update and token expiry before retrying."
    }
  }
}

removed {
  from = terraform_data.gc_cp3_reader
  lifecycle {
    destroy = false
  }
}
