variable "identity_provider_arn" {
  type        = string
  description = "Identity provider used to trust AP Compute account"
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
