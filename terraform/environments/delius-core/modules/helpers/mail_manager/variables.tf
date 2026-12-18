variable "env_name" {
  description = "Name of the env"
  type        = string
}

variable "vpc_id" {
  description = "ID of the VPC"
  type        = string
}

variable "pwm_sg_id" {
  description = "PWM's ECS task Security Group ID"
  type        = string
}

variable "subnet_ids" {
  description = "IDs of the private subnets"
  type        = list(string)
}

variable "ses_domain_identity_arn" {
  description = "ARN of the SES domain identity"
  type        = string
}