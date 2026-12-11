#### This file can be used to store locals specific to the member account ####

locals {
  ses_iam_user    = try(local.application_data.accounts[local.environment].ses_iam_user, null)
  ses_secret_name = try(local.application_data.accounts[local.environment].ses_secret_name, null)

  # Web ACLs created by the Firewall Manager Shield Advanced auto-remediation policy
  shield_fms_web_acl_names = {
    development   = "FMManagedWebACLV2-shield_advanced_auto_remediate-1654590618234"
    preproduction = "FMManagedWebACLV2-shield_advanced_auto_remediate-1676603688386"
  }
}
