locals {
  dlt_version           = "v4.3.8"
  dlt_admin_secret_name = "dlt-admin-email"

  dlt_admin_secret_exists = contains(data.aws_secretsmanager_secrets.dlt_admin_email.names, local.dlt_admin_secret_name)
  dlt_admin_email         = try(data.aws_secretsmanager_secret_version.dlt_admin_email[0].secret_string, "")

  # The secret only decides the first create; prevent_destroy on the stack stops a later bad value removing it.
  dlt_enabled = local.is-development && nonsensitive(can(regex("(?i)^[^@\\s]+@[^@\\s]+\\.[a-z]{2,}$", local.dlt_admin_email)))
}

resource "aws_secretsmanager_secret" "dlt_admin_email" {
  #checkov:skip=CKV_AWS_149: "Holds an email address only; the AWS managed key is enough"
  #checkov:skip=CKV2_AWS_57: "Not a credential, nothing to rotate"
  count = local.is-development ? 1 : 0

  name        = local.dlt_admin_secret_name
  description = "Email for the Distributed Load Testing console admin. Set the value from the console."
  tags        = local.tags
}

resource "aws_secretsmanager_secret_version" "dlt_admin_email" {
  count = local.is-development ? 1 : 0

  secret_id     = aws_secretsmanager_secret.dlt_admin_email[0].id
  secret_string = "REPLACE_WITH_EMAIL"

  lifecycle {
    ignore_changes = [secret_string]
  }
}

data "aws_secretsmanager_secrets" "dlt_admin_email" {
  filter {
    name   = "name"
    values = [local.dlt_admin_secret_name]
  }
}

data "aws_secretsmanager_secret_version" "dlt_admin_email" {
  count = local.dlt_admin_secret_exists ? 1 : 0

  secret_id = local.dlt_admin_secret_name
}

# The component plan_apply matrix runs against every ccms-pui environment; DLT only exists in development.
resource "aws_cloudformation_stack" "distributed_load_testing" {
  #checkov:skip=CKV_AWS_124: "The template is provided by AWS"
  count = local.dlt_enabled ? 1 : 0

  name         = "distributed-load-testing"
  template_url = "https://solutions-reference.s3.amazonaws.com/distributed-load-testing-on-aws/${local.dlt_version}/distributed-load-testing-on-aws.template"
  capabilities = ["CAPABILITY_IAM"]
  on_failure   = "DELETE"

  parameters = {
    AdminName       = "ccms-pui-loadtest"
    AdminEmail      = local.dlt_admin_email
    ExistingVPCId   = data.aws_vpc.shared.id
    ExistingSubnetA = data.aws_subnet.private_subnets_a.id
    ExistingSubnetB = data.aws_subnet.private_subnets_b.id
    DeployMCPServer = "No"
  }

  # CloudFormation rejects empty tag values, and blank default_tags (slack-channel) are sent even if filtered out.
  tags = { for k, v in local.tags : k => (v == "" ? "none" : tostring(v)) }

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [parameters["AdminEmail"]]
  }
}

output "dlt_console_url" {
  value = try(aws_cloudformation_stack.distributed_load_testing[0].outputs["ConsoleURL"], null)
}
