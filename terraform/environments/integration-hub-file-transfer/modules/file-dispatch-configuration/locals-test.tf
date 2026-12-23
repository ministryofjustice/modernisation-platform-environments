data "aws_caller_identity" "test_harness_destination" {
  count = var.environment == "test" ? 1 : 0
}

data "aws_kms_alias" "test_harness_destination" {
  count = var.environment == "test" ? 1 : 0

  name = "alias/s3/integration-hub-file-transfer-test-test-harness"
}

locals {
  test_harness_destination_account_id = one(
    data.aws_caller_identity.test_harness_destination[*].account_id
  )

  test_harness_destination_kms_key_arn = one(
    data.aws_kms_alias.test_harness_destination[*].target_key_arn
  )

  test_harness_failure_notifications = {
    on_failure = {
      slack = {
        recipient_id = "test-harness-failures"
        workspace_id = "T02DYEB3A"   # Justice Digital
        channel_id   = "C0CEGV299DJ" # integration-hub-test-alerts
      }
    }
  }

  test = {
    test-harness = {
      "/push-to-s3/" = {
        action = {
          name = "push-to-s3"
          push_to_s3 = {
            bucket_id              = "integration-hub-file-transfer-test-test-harness"
            bucket_region          = "eu-west-2"
            destination_account_id = local.test_harness_destination_account_id
            destination_prefix     = "push-to-s3/"
            kms_key_arn            = local.test_harness_destination_kms_key_arn
          }
        }
        notifications = local.test_harness_failure_notifications
      }

      "/quarantine/" = {
        action = null
        notifications = {
          on_failure = {
            slack = {
              recipient_id = "test-harness-quarantine"
              workspace_id = "T02DYEB3A"
              channel_id   = "C0CV19B4FDZ"
            }
          }
        }
      }

      "/hosted-pickup/" = {
        action = {
          name = "push-to-s3-with-hosted-pickup"
          push_to_s3_with_hosted_pickup = {
            destination_prefix = "pickup/"
            retention_days     = 1
          }
        }
        notifications = {}
      }

      "/pull-from-presigned-url/" = {
        # The notification component retains the clean copy for the access-control test.
        action = null
        notifications = {
          on_pickup_ready = {
            email = null
            slack = {
              recipient_id = "test-harness-presigned"
              workspace_id = "T02DYEB3A"   # Justice Digital
              channel_id   = "C0CEGV299DJ" # integration-hub-test-alerts
            }
            teams = null
          }
        }
        pickup = {
          recipient_id = "test-harness-presigned"
          # Existing web-app membership is managed by root; this grants pickup reads only.
          authorised_groups = {
            azure-aws-sso-integration-hub = "1622e2b4-9011-7000-b2fc-87228b7308cd"
          }
        }
      }
    }
  }
}