variable "first_mock_tenant" {
  type = string
}

variable "accounts" {
  type = map(object({
    pdc_enabled        = bool
    pdc_agent_deployed = optional(bool, false)
  }))
  default = {
    disabled-development = { pdc_enabled = false }
  }
}

variable "environment" {
  type    = string
  default = "development"
}

variable "use_environment_configuration" {
  type    = bool
  default = false
}

module "checked_in_configuration" {
  source = "./configuration"

  providers = {
    aws                             = aws
    aws.shared-configuration-access = aws
  }

  environment = var.environment
}

locals {
  environment      = var.environment
  application_name = "observability-platform"
  tags             = { application = "observability-platform" }
  gc_accounts      = var.use_environment_configuration ? module.checked_in_configuration.pdc_accounts : var.accounts
  all_account_ids = {
    for i, name in keys(local.gc_accounts) : name => sensitive(format("%012d", tonumber(var.first_mock_tenant) + i))
  }
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

output "marker_id" {
  value = try(terraform_data.gc_pdc_refresh["new-development"].id, null)
}
