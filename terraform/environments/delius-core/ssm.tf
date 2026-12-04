##########################
# account ssm parameters #
##########################


resource "aws_ssm_parameter" "hmpps_bot_priv_key" {
  #checkov:skip=CKV_AWS_337: "Standard KMS is fine"
  name  = "/github/hmpps_bot_priv_key"
  type  = "SecureString"
  value = "INITIAL_VALUE_OVERRIDDEN"
  lifecycle {
    ignore_changes = [
      value
    ]
  }
}

resource "aws_ssm_parameter" "hmpps_bot_installation_id" {
  #checkov:skip=CKV_AWS_337: "Standard KMS is fine"
  name  = "/github/hmpps_bot_installation_id"
  type  = "SecureString"
  value = "INITIAL_VALUE_OVERRIDDEN"
  lifecycle {
    ignore_changes = [
      value
    ]
  }
}

resource "aws_ssm_parameter" "hmpps_bot_app_id" {
  #checkov:skip=CKV_AWS_337: "Standard KMS is fine"
  name  = "/github/hmpps_bot_app_id"
  type  = "SecureString"
  value = "INITIAL_VALUE_OVERRIDDEN"
  lifecycle {
    ignore_changes = [
      value
    ]
  }
}

resource "aws_ssm_parameter" "account_ids" {
  #checkov:skip=CKV_AWS_337: "Standard KMS is fine"
  name        = "account_ids"
  description = "Selected modernisation platform AWS account IDs for use by ansible"
  type        = "SecureString"
  key_id      = data.aws_kms_key.general_shared.arn
  value = jsonencode({
    for key, value in local.environment_management.account_ids :
    key => value if contains(["hmpps-oem-${local.environment}"], key)
  })

  tags = { Name = "account_ids" }
}

resource "aws_ssm_parameter" "xsiam_http_endpoint_url" {
  count = local.is-preproduction || local.is-production ? 1 : 0
  
  #checkov:skip=CKV_AWS_337: "Standard KMS is fine"
  name        = "/xsiam/http_endpoint_url"
  description = "XSIAM HTTPS endpoint URL for firehose delivery"
  type        = "SecureString"
  value       = "INITIAL_VALUE_OVERRIDDEN"

  lifecycle {
    ignore_changes = [value]
  }

  tags = { Name = "xsiam_http_endpoint_url" }
}
