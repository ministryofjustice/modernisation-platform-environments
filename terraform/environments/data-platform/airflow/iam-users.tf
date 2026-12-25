module "mwaa_ses_iam_user" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for versions
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions

  source  = "terraform-aws-modules/iam/aws//modules/iam-user"
  version = "6.12.0"

  name                 = "mwaa-ses"
  create_login_profile = false

  policies = {
    mwaa_ses_policy = module.mwaa_ses_policy.arn
  }

  tags = local.tags
}
