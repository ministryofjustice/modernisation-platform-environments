mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = { account_id = "@MOCK_PLATFORM_ACCOUNT@" }
  }
  mock_data "aws_region" {
    defaults = { region = "eu-west-2" }
  }
  mock_data "aws_lambda_functions" {
    defaults = { function_names = [] }
  }
  mock_data "aws_secretsmanager_secrets" {
    defaults = { names = [] }
  }
  mock_resource "aws_secretsmanager_secret" {
    defaults = { arn = "arn:aws:secretsmanager:eu-west-2:@MOCK_PLATFORM_ACCOUNT@:secret:grafana-cloud/pdc/mock-ABCDEF" }
  }
  mock_resource "aws_kms_key" {
    defaults = { arn = "arn:aws:kms:eu-west-2:@MOCK_PLATFORM_ACCOUNT@:key/12345678-1234-1234-1234-abcdefabcdef" }
  }
}

mock_provider "grafana" {
  alias = "cloud"
}

mock_provider "grafana" {
  alias = "stack"
}

run "protected_secrets" {
  command = apply

  variables {
    accounts = {
      sprinkler-development = { pdc_enabled = true }
      cooker-development    = { pdc_enabled = true }
    }
  }

  # Set up just the pre-existing protected secrets; this test does not need to issue tokens.
  plan_options {
    target = [aws_secretsmanager_secret.gc_pdc_token]
  }
}

run "unsafe_account_disablement" {
  command = plan

  variables {
    accounts = {
      sprinkler-development = { pdc_enabled = false }
      cooker-development    = { pdc_enabled = false }
    }
  }
}
