locals {
  dlt_version     = "v4.3.8"
  dlt_admin_email = "REPLACE_WITH_TEAM_MAILBOX"
}

# The component plan_apply matrix runs against every ccms-pui environment; DLT only exists in development.
resource "aws_cloudformation_stack" "distributed_load_testing" {
  #checkov:skip=CKV_AWS_124: "The template is provided by AWS"
  count = local.is-development ? 1 : 0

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

  tags = local.tags

  timeouts {
    create = "60m"
    update = "60m"
    delete = "60m"
  }

  lifecycle {
    precondition {
      condition     = can(regex("^[^@\\s]+@[^@\\s]+\\.[a-z]{2,}$", local.dlt_admin_email))
      error_message = "Set dlt_admin_email to the team mailbox that receives the DLT console login."
    }
  }
}

output "dlt_console_url" {
  value = try(aws_cloudformation_stack.distributed_load_testing[0].outputs["ConsoleURL"], null)
}
