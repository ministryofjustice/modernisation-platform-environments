module "github_app_parameters" {
  for_each = local.is-development ? toset(["id", "key-base64", "webhook-secret"]) : toset([])

  source = "git::https://github.com/terraform-aws-modules/terraform-aws-ssm-parameter.git?ref=c798b114a38a36d278e2ba74550bf52f9b944563" # v2.1.2

  name   = "/${local.component_name}/github-app/${each.key}"
  type   = "SecureString"
  key_id = module.kms_key[0].key_arn

  value                = "CHANGEME"
  ignore_value_changes = true
}
