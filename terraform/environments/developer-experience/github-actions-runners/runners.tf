module "runners" {
  count = local.is-development ? 1 : 0

  source = "git::https://github.com/github-aws-runners/terraform-aws-github-runner.git?ref=f975153d6749b2ea2ddebc8d8cf5911196a1973a" # v8.1.1

  aws_region = data.aws_region.current.region
  vpc_id     = data.aws_vpc.shared.id
  subnet_ids = data.aws_subnets.shared-private.ids
  prefix     = local.component_name

  github_app = {
    id_ssm = {
      name = module.github_app_parameters["id"].ssm_parameter_name
      arn  = module.github_app_parameters["id"].ssm_parameter_arn
    }
    key_base64_ssm = {
      name = module.github_app_parameters["key-base64"].ssm_parameter_name
      arn  = module.github_app_parameters["key-base64"].ssm_parameter_arn
    }
    webhook_secret_ssm = {
      name = module.github_app_parameters["webhook-secret"].ssm_parameter_name
      arn  = module.github_app_parameters["webhook-secret"].ssm_parameter_arn
    }
  }
  kms_key_arn = module.kms_key[0].key_arn

  lambda_s3_bucket                 = module.s3_bucket[0].s3_bucket_id
  webhook_lambda_s3_key            = "lambdas/v8.1.1/webhook.zip"
  webhook_lambda_s3_object_version = "1vLDMTatg1r825azT.8Pwr6ko3wX1CW4"
  runners_lambda_s3_key            = "lambdas/v8.1.1/runners.zip"
  runners_lambda_s3_object_version = "Icq4ytPeFq7q0glWxXZ3YT1kh6RQ7wwh"
  syncer_lambda_s3_key             = "lambdas/v8.1.1/runner-binaries-syncer.zip"
  syncer_lambda_s3_object_version  = "68ql0P8n_upgq3lmfevxSPjDEoOUqDCg"

  enable_organization_runners             = true
  enable_ephemeral_runners                = true
  enable_jit_config                       = true
  enable_job_queued_check                 = true
  enable_runner_bidirectional_label_match = true
  runner_group_name                       = "developer-experience-prototype"
  runner_name_prefix                      = "${local.component_name}-"
  runner_disable_default_labels           = true
  runner_extra_labels                     = ["moj-amazon-linux-on-demand-x64"]
  repository_white_list                   = ["ministryofjustice/developer-experience-github-actions-runners"]

  instance_target_capacity_type = "on-demand"
  instance_types                = ["m5.large"]
  runners_maximum_count         = 2
}

output "runner_webhook_endpoint" {
  description = "Webhook endpoint for the GitHub App."
  value       = local.is-development ? module.runners[0].webhook.endpoint : null
}
