#tfsec:ignore:avd-aws-0057 https://github.com/ministryofjustice/observability-platform/issues/57
#tfsec:ignore:avd-aws-0066 AWS X-Ray instrumentation is not enabled in the function's code
module "grafana_api_key_rotator" {
  #checkov:skip=CKV_TF_1:Module is from Terraform registry
  #checkov:skip=CKV_TF_2:Module registry does not support tags for versions
  #checkov:skip=CKV_AWS_258:Function is not invoked by URL

  source  = "terraform-aws-modules/lambda/aws"
  version = "8.13.3"

  publish        = true
  create_package = false

  function_name = "grafana-api-key-rotator"
  description   = "Rotates the Grafana API key used by Terraform"
  package_type  = "Image"
  memory_size   = 2048
  timeout       = 120
  image_uri     = "374269020027.dkr.ecr.eu-west-2.amazonaws.com/observability-platform-grafana-api-key-rotator:${local.environment_configuration_amg.grafana_api_key_rotator_version}"

  environment_variables = merge(
    {
      WORKSPACE_ID = module.managed_grafana.workspace_id
      SECRET_ID    = aws_secretsmanager_secret.grafana_api_key.id
    },
    # Development uses service-account tokens; production still runs 1.0.10.
    local.environment == "development" ? {
      WORKSPACE_SERVICE_ACCOUNT_NAME = aws_grafana_workspace_service_account.automation.name
      } : {
      WORKSPACE_API_KEY_NAME = "observability-platform-automation" #checkov:skip=CKV_SECRET_6:This a reference to a secret, not a secret itself
    }
  )

  attach_policy_statements = true
  policy_statements = {
    "grafana" = {
      sid    = "Grafana"
      effect = "Allow"
      actions = local.environment == "development" ? [
        "grafana:ListWorkspaceServiceAccounts",
        "grafana:ListWorkspaceServiceAccountTokens",
        "grafana:CreateWorkspaceServiceAccountToken",
        "grafana:DeleteWorkspaceServiceAccountToken"
        ] : [
        "grafana:CreateWorkspaceApiKey",
        "grafana:DeleteWorkspaceApiKey"
      ]
      resources = [module.managed_grafana.workspace_arn]
    }
    "secretsmanager" = {
      sid       = "SecretsManager"
      effect    = "Allow"
      actions   = ["secretsmanager:UpdateSecret"]
      resources = [aws_secretsmanager_secret.grafana_api_key.arn]
    }
  }

  allowed_triggers = {
    "eventbridge" = {
      principal  = "events.amazonaws.com"
      source_arn = aws_cloudwatch_event_rule.grafana_api_key_rotator.arn
    }
  }
}

# Weekly rotation schedule
resource "aws_cloudwatch_event_rule" "grafana_api_key_rotator" {
  name                = "grafana-api-key-rotator"
  schedule_expression = "cron(0 2 ? * MON *)"
}

resource "aws_cloudwatch_event_target" "grafana_api_key_rotator" {
  rule      = aws_cloudwatch_event_rule.grafana_api_key_rotator.name
  target_id = "grafana-api-key-rotator"
  arn       = module.grafana_api_key_rotator.lambda_function_arn
}
