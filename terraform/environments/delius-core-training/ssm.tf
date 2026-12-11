##########################
# account ssm parameters #
##########################
resource "aws_ssm_parameter" "hmpps_bot_priv_key" {
  #checkov:skip=CKV_AWS_337: "Standard KMS is fine"
  name  = "/github/hmpps_bot_priv_key"
  type  = "SecureString"
  value = "INITIAL_VALUE_OVERRIDDEN"
  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "hmpps_bot_installation_id" {
  #checkov:skip=CKV_AWS_337: "Standard KMS is fine"
  name  = "/github/hmpps_bot_installation_id"
  type  = "SecureString"
  value = "INITIAL_VALUE_OVERRIDDEN"
  lifecycle {
    ignore_changes = [value]
  }
}

resource "aws_ssm_parameter" "hmpps_bot_app_id" {
  #checkov:skip=CKV_AWS_337: "Standard KMS is fine"
  name  = "/github/hmpps_bot_app_id"
  type  = "SecureString"
  value = "INITIAL_VALUE_OVERRIDDEN"
  lifecycle {
    ignore_changes = [value]
  }
}