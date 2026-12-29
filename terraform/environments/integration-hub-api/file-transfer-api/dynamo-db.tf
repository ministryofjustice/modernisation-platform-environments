module "dynamodb_transfer_clients" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/dynamodb-table/aws"
  version = "5.5.0"

  name         = "${local.resource_name_prefix}-transfer-clients"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "client_id"
  attributes   = [{ name = "client_id", type = "S" }]
  table_class  = "STANDARD"
  timeouts     = { create = "60m", delete = "60m", update = "60m" }
  tags         = local.tags
}

module "dynamodb_auth_roles" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/dynamodb-table/aws"
  version = "5.5.0"

  name         = "${local.resource_name_prefix}-auth-roles"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "role_name"
  attributes   = [{ name = "role_name", type = "S" }]
  table_class  = "STANDARD"
  timeouts     = { create = "60m", delete = "60m", update = "60m" }
  tags         = local.tags
}

module "dynamodb_auth_principals" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/dynamodb-table/aws"
  version = "5.5.0"

  name         = "${local.resource_name_prefix}-auth-principals"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "auth_lookup_key"
  attributes   = [{ name = "auth_lookup_key", type = "S" }]
  table_class  = "STANDARD"
  timeouts     = { create = "60m", delete = "60m", update = "60m" }
  tags         = local.tags
}

module "dynamodb_multipart_uploads" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/dynamodb-table/aws"
  version = "5.5.0"

  name               = "${local.resource_name_prefix}-multipart-uploads"
  billing_mode       = "PAY_PER_REQUEST"
  hash_key           = "transfer_ticket"
  attributes         = [{ name = "transfer_ticket", type = "S" }]
  table_class        = "STANDARD"
  timeouts           = { create = "60m", delete = "60m", update = "60m" }
  ttl_enabled        = true
  ttl_attribute_name = "expires_at_epoch"
  tags               = local.tags
}

module "dynamodb_transfer_status" {
  #checkov:skip=CKV_TF_1:Module registry does not support commit hashes for pinned versions
  source  = "terraform-aws-modules/dynamodb-table/aws"
  version = "5.5.0"

  name         = "${local.resource_name_prefix}-transfer-status"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "transfer_ticket"
  attributes = [
    { name = "transfer_ticket", type = "S" },
    { name = "file_id", type = "S" },
  ]
  global_secondary_indexes = [
    {
      name            = "file_id-index"
      hash_key        = "file_id"
      projection_type = "KEYS_ONLY"
    }
  ]

  server_side_encryption_enabled     = true
  server_side_encryption_kms_key_arn = module.kms_transfer_status.key_arn
  point_in_time_recovery_enabled     = true
  deletion_protection_enabled        = true
  table_class                        = "STANDARD"
  ttl_enabled                        = true
  ttl_attribute_name                 = "expires_at_epoch"
  timeouts                           = { create = "60m", delete = "60m", update = "60m" }
  tags                               = local.tags
}

resource "aws_dynamodb_table_item" "transfer_client" {
  for_each = local.transfer_clients

  table_name = module.dynamodb_transfer_clients.dynamodb_table_id
  hash_key   = "client_id"
  item = jsonencode({
    client_id             = { S = each.key }
    enabled               = { BOOL = each.value.enabled }
    key_prefix            = { S = coalesce(each.value.key_prefix, each.key) }
    max_upload_size_bytes = { N = tostring(each.value.max_upload_size_bytes) }
    allowed_content_types = { L = [for value in each.value.allowed_content_types : { S = value }] }
  })
}

resource "aws_dynamodb_table_item" "auth_role" {
  for_each = local.auth_roles

  table_name = module.dynamodb_auth_roles.dynamodb_table_id
  hash_key   = "role_name"
  item = jsonencode({
    role_name          = { S = each.key }
    allowed_client_ids = { L = [for client_id in each.value.allowed_client_ids : { S = client_id }] }
  })
}

resource "aws_dynamodb_table_item" "auth_user_principal" {
  for_each = local.auth_users

  table_name = module.dynamodb_auth_principals.dynamodb_table_id
  hash_key   = "auth_lookup_key"
  item = jsonencode({
    auth_lookup_key = { S = "basic#${each.key}" }
    principal_id    = { S = each.key }
    auth_type       = { S = "basic" }
    enabled         = { BOOL = each.value.enabled }
    role_name       = { S = each.value.role_name }
    secret_name     = { S = module.api_user_credentials_secret[each.key].secret_name }
  })
}

resource "aws_dynamodb_table_item" "auth_system_principal" {
  for_each = local.auth_system_principals

  table_name = module.dynamodb_auth_principals.dynamodb_table_id
  hash_key   = "auth_lookup_key"
  item = jsonencode({
    auth_lookup_key = { S = "bearer#${each.key}" }
    principal_id    = { S = each.key }
    auth_type       = { S = "bearer" }
    enabled         = { BOOL = each.value.enabled }
    role_name       = { S = each.value.role_name }
    secret_name     = { S = module.api_system_bearer_token_secret[each.key].secret_name }
  })
}