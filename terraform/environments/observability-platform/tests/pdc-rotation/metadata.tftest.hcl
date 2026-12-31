mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "@MOCK_PLATFORM_ACCOUNT@" }
  }
  mock_data "aws_region" {
    defaults = { region = "eu-west-2" }
  }
  mock_data "aws_ssm_parameters_by_path" {
    defaults = { names = [], values = [] }
  }
  mock_data "aws_lambda_functions" {
    defaults = { function_names = ["grafana-pdc-token-rotator"] }
  }
  mock_data "aws_lambda_function" {
    defaults = { reserved_concurrent_executions = 0, tags = { "pdc:handoff" = "reconciled" } }
  }
  mock_data "aws_secretsmanager_secrets" {
    defaults = { names = [] }
  }
  mock_data "aws_secretsmanager_secret_rotation" {
    defaults = { rotation_enabled = false }
  }
  mock_data "aws_secretsmanager_secret_versions" {
    defaults = { versions = [{ version_stages = ["AWSCURRENT", "AWSPENDING"] }] }
  }
  mock_resource "aws_secretsmanager_secret" {
    defaults = { arn = "arn:aws:secretsmanager:eu-west-2:@MOCK_PLATFORM_ACCOUNT@:secret:grafana-cloud/pdc/mock-ABCDEF" }
  }
  mock_resource "aws_secretsmanager_secret_version" {
    defaults = { version_stages = ["AWSCURRENT"], version_id = "new-version" }
  }
  mock_resource "aws_iam_role" {
    defaults = { arn = "arn:aws:iam::@MOCK_PLATFORM_ACCOUNT@:role/grafana-pdc-token-rotator" }
  }
  mock_resource "aws_iam_policy" {
    defaults = { arn = "arn:aws:iam::@MOCK_PLATFORM_ACCOUNT@:policy/grafana-pdc-token-rotator" }
  }
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:eu-west-2:@MOCK_PLATFORM_ACCOUNT@:key/@MOCK_KEY_ID@" }
  }
}

mock_provider "grafana" {
  alias = "cloud"
  mock_resource "grafana_cloud_private_data_source_connect_network" {
    defaults = { id = "prod-gb-south-1:raw-id", pdc_network_id = "raw-id" }
  }
  mock_resource "grafana_cloud_access_policy_rotating_token" {
    defaults = { token = "synthetic-token", expires_at = "2027-03-11T10:00:00Z" }
  }
}

mock_provider "grafana" {
  alias = "stack"
}

variables {
  accounts = { "new-development" = { pdc_enabled = true, pdc_agent_deployed = true } }
}

run "live_writer" {
  command = plan
  override_data {
    target = data.aws_lambda_function.gc_pdc_legacy
    values = { reserved_concurrent_executions = 1, tags = { "pdc:handoff" = "reconciled" } }
  }
  expect_failures = [data.aws_lambda_function.gc_pdc_legacy]
}

run "unconfirmed_journal" {
  command = plan
  override_data {
    target = data.aws_lambda_function.gc_pdc_legacy
    values = { reserved_concurrent_executions = 0, tags = {} }
  }
  expect_failures = [data.aws_lambda_function.gc_pdc_legacy]
}

run "native_schedule" {
  command = plan
  override_data {
    target = data.aws_secretsmanager_secret_rotation.gc_pdc
    values = { rotation_enabled = true }
  }
  expect_failures = [data.aws_secretsmanager_secret_rotation.gc_pdc]
}

run "separate_pending" {
  command = plan
  override_data {
    target = data.aws_secretsmanager_secret_versions.gc_pdc
    values = { versions = [{ version_stages = ["AWSCURRENT"] }, { version_stages = ["AWSPENDING"] }] }
  }
  expect_failures = [data.aws_secretsmanager_secret_versions.gc_pdc]
}

run "missing_current" {
  command = plan
  override_data {
    target = data.aws_secretsmanager_secret_versions.gc_pdc
    values = { versions = [] }
  }
  expect_failures = [data.aws_secretsmanager_secret_versions.gc_pdc]
}

run "unfinished_bootstrap" {
  command = plan
  override_data {
    target = data.aws_secretsmanager_secret_versions.gc_pdc
    values = { versions = [{ version_stages = ["AWSCURRENT", "PDCBOOTSTRAP"] }] }
  }
  expect_failures = [data.aws_secretsmanager_secret_versions.gc_pdc]
}

run "schedule_before_agents" {
  command = plan
  variables { accounts = { "new-development" = { pdc_enabled = true } } }
  override_data {
    target = data.aws_secretsmanager_secrets.gc_pdc
    values = { names = ["grafana-cloud/pdc/@MOCK_TENANT_ACCOUNT@"] }
  }
  override_data {
    target = data.aws_secretsmanager_secret_rotation.gc_pdc
    values = { rotation_enabled = true }
  }
  expect_failures = [data.aws_secretsmanager_secret_rotation.gc_pdc]
}

run "empty_stack" {
  variables { accounts = {} }
  assert {
    condition     = length(grafana_cloud_access_policy_rotating_token.gc_pdc) == 0 && length(aws_iam_role.gc_pdc_refresh) == 0
    error_message = "No tokens or bridge without opt-ins."
  }
}

run "first_issuance_before_agents" {
  variables { accounts = { "new-development" = { pdc_enabled = true } } }
  override_data {
    target = data.aws_lambda_functions.gc_pdc
    values = { function_names = [] }
  }
  assert {
    condition = (
      length(aws_secretsmanager_secret_version.gc_pdc_token) == 1 &&
      length(terraform_data.gc_pdc_refresh) == 0 &&
      length(data.aws_secretsmanager_secret_versions.gc_pdc) == 0 &&
      length(aws_iam_role.gc_pdc_refresh) == 0
    )
    error_message = "Provision the token without requiring an absent service or role."
  }
}

run "enable_refresh" {
  assert {
    condition = (
      terraform_data.gc_pdc_refresh["new-development"].triggers_replace == "new-version" &&
      grafana_cloud_access_policy_rotating_token.gc_pdc["new-development"].access_policy_id == "raw-id" &&
      grafana_cloud_access_policy_rotating_token.gc_pdc["new-development"].region == "prod-gb-south-1" &&
      aws_secretsmanager_secret.gc_pdc_token["new-development"].name == "grafana-cloud/pdc/@MOCK_TENANT_ACCOUNT@" &&
      jsondecode(aws_iam_policy.gc_pdc_refresh[0].policy).Statement[0].Condition.StringEquals["aws:ResourceAccount"] == ["@MOCK_TENANT_ACCOUNT@"]
    )
    error_message = "Bind only the deployed account to the original network, secret and refresh role."
  }
  assert {
    condition = alltrue([
      for policy in [aws_secretsmanager_secret_policy.gc_pdc_token["new-development"].policy, aws_kms_key.gc_pdc_token["new-development"].policy] :
      strcontains(policy, "arn:aws:iam::@MOCK_TENANT_ACCOUNT@:role/grafana-pdc-agent-execution") && !strcontains(policy, "grafana-pdc-token-rotator")
    ])
    error_message = "The execution role keeps access; the old rotator must not have access."
  }
}

run "no_second_roll" {
  assert {
    condition     = terraform_data.gc_pdc_refresh["new-development"].id == run.enable_refresh.marker_id
    error_message = "No new version means no deployment."
  }
}

run "development" {
  command   = plan
  state_key = "development"
  variables { use_environment_configuration = true }
  assert {
    condition = (
      length(grafana_cloud_access_policy_rotating_token.gc_pdc) == 3 &&
      keys(terraform_data.gc_pdc_refresh) == [for name, account in local.gc_accounts : name if account.pdc_agent_deployed]
    )
    error_message = "Check the development inventory."
  }
}

run "production" {
  command   = plan
  state_key = "production"
  variables {
    use_environment_configuration = true
    environment                   = "production"
  }
  assert {
    condition = (
      length(grafana_cloud_access_policy_rotating_token.gc_pdc) == 11 &&
      keys(terraform_data.gc_pdc_refresh) == [for name, account in local.gc_accounts : name if account.pdc_agent_deployed]
    )
    error_message = "Check the production inventory."
  }
}
