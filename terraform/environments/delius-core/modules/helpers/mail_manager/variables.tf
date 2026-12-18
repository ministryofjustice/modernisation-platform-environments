variable "env_name" {
  description = "Name of the env"
  type        = string
}

variable "vpc_id" {
  description = "ID of the VPC"
  type        = string
}

variable "subnet_ids" {
  description = "IDs of the private subnets"
  type        = list(string)
}

variable "route53_inner_zone_name" {
  description = "Name of the core services route53 private hosted zone"
  type        = string
}

variable "route53_inner_zone_id" {
  description = "ID of the core services route53 private hosted zone"
  type        = string
}

variable "ses_domain_identity_arn" {
  description = "ARN of the SES domain identity"
  type        = string
}