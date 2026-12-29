variable "environment_management" {
  type = any
}

variable "name" {
  type = string
}

variable "identity_centre_team" {
  type = string
}

variable "aws_accounts" {
  type = map(object({
    cloudwatch_enabled                 = optional(bool, true)
    cloudwatch_shared_with_teams       = optional(list(string), [])
    cloudwatch_custom_namespaces       = optional(string)
    amazon_prometheus_query_enabled    = optional(bool, false)
    amazon_prometheus_workspace_region = optional(string)
    amazon_prometheus_workspace_id     = optional(string)
    xray_enabled                       = optional(bool, false)
    athena_enabled                     = optional(bool, false)
    athena_config = optional(map(object({
      database  = string
      workgroup = string
    })))
  }))
  default = {
    default = {
      amazon_prometheus_workspace_id = ""
    }
  }
}

variable "nonmp_account_ids" {
  description = "Map of account IDs not present in the environment_management secret (excluding Modernisation Platform)"
  type        = map(string)
  default     = {}
}

variable "all_account_ids" {
  type = map(string)
}
