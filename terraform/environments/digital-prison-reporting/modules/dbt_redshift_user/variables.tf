variable "project_id" {
  type        = string
  description = "Project short id, e.g. dpr"
}

variable "env" {
  type        = string
  description = "Environment name, e.g. development"
}

variable "user_key" {
  type        = string
  description = "Stable key for this user (generic, sentence_plan, …). Used in resource names."
}

variable "username" {
  type        = string
  description = "Redshift database username, e.g. datahub_dbt_generic"
}

variable "grant_create_on_database" {
  type        = bool
  description = "Whether to GRANT CREATE ON DATABASE so dbt can create ci_/live schemas"
  default     = true
}

variable "source_schemas" {
  type        = list(string)
  description = "Schemas this user may read (USAGE + SELECT ON ALL TABLES)"
  default     = []
}

variable "database_name" {
  type        = string
  description = "Redshift database name"
  default     = "datamart"
}

variable "cluster_identifier" {
  type        = string
  description = "Redshift cluster identifier"
}

variable "cluster_endpoint" {
  type        = string
  description = "Redshift cluster endpoint hostname"
}

variable "cluster_port" {
  type        = number
  description = "Redshift cluster port"
}

variable "admin_db_user" {
  type        = string
  description = "Admin user that runs CREATE USER / GRANT via the Data API"
  default     = "dpruser"
}

variable "kms_key_arn" {
  type        = string
  description = "KMS key ARN for the Secrets Manager secret"
}

variable "cluster_arn" {
  type        = string
  description = "Redshift cluster ARN (for DescribeClusters)"
}

variable "account_id" {
  type        = string
  description = "AWS account ID (for Redshift IAM resource ARNs and the GitHub OIDC provider)"
}

variable "account_region" {
  type        = string
  description = "AWS region (for Redshift IAM resource ARNs)"
}

variable "github_oidc_subs" {
  type        = list(string)
  description = "GitHub Actions OIDC subject patterns allowed to assume this user's deploy role"
  # Immutable claim format: repo:ORG@ORG_ID/REPO@REPO_ID:*
  default = ["repo:ministryofjustice@2203574/hmpps-datahub-data-products@1456835901:*"]
}

variable "create_github_role" {
  type        = bool
  description = "Create a per-user GitHub OIDC role scoped to this Redshift username"
  default     = true
}

variable "jira" {
  type        = string
  description = "Jira ticket id for dpr-jira tags"
  default     = "DHS-996"
}

variable "tags" {
  type        = map(string)
  description = "Tags to apply to created resources"
  default     = {}
}
