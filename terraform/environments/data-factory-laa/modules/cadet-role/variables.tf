variable "identity_provider_arn" {
  type        = string
  description = "Identity provider used to trust AP Compute account"
}

variable "extra_role_arns" {
  description = "Optional list of IAM role ARNs allowed to assume this role."
  type        = list(string)
  default     = []
}

variable "kms_key_arn" {
  type = string
}

variable "athena_workgroup_arn" {
  type        = string
  description = "Athena workgroup to be used by CaDeT"
}

variable "dbt_target_buckets" {
  type        = list(string)
  description = "dbt target bucket names"
}

variable "athena_results_bucket" {
  type        = string
  description = "Bucket name for athena query results"
}
