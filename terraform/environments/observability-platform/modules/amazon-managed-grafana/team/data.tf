data "aws_ssoadmin_instances" "main" {}

data "aws_identitystore_groups" "this" {
  identity_store_id = tolist(data.aws_ssoadmin_instances.main.identity_store_ids)[0]
}
