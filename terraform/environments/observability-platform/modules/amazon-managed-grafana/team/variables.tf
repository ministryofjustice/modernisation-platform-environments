variable "name" {
  type = string
}

variable "identity_centre_team" {
  type = string
}

variable "aws_accounts" {
  type = map(object({
    cloudwatch_enabled              = optional(bool, true)
    xray_enabled                    = optional(bool, false)
    amazon_prometheus_query_enabled = optional(bool, false)
    athena_enabled                  = optional(bool, false)
  }))
}
