data "terraform_remote_state" "benefit_checker_api" {
  backend   = "s3"
  workspace = terraform.workspace

  config = {
    bucket               = "modernisation-platform-terraform-state"
    key                  = "terraform.tfstate"
    region               = "eu-west-2"
    workspace_key_prefix = "environments/members/integration-hub-api/benefit-checker-api"
  }
}
