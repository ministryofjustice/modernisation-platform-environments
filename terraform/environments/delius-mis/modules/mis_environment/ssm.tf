######################################
# S3 Bucket for ssm session manager
######################################
module "s3_bucket_ssm_sessions" {

  source = "github.com/ministryofjustice/modernisation-platform-terraform-s3-bucket?ref=9facf9fc8f8b8e3f93ffbda822028534b9a75399" # v9.0.0


  bucket_prefix      = "${var.account_info.application_name}-${var.env_name}-ssm-sessions"
  versioning_enabled = false

  providers = {
    aws.bucket-replication = aws
  }

  tags = local.tags
}
