locals {
  development = {
    products-poc = {
      "/uploads/" = {
        # The notification component retains the clean copy for this API trial.
        action = null
        notifications = {
          on_pickup_ready = {
            email = null
            slack = {
              recipient_id = "products-poc-slack-test"
              workspace_id = "T02DYEB3A"   # Justice Digital
              channel_id   = "C0CAB9Q6S2U" # integration-hub-alerts
            }
            teams = null
          }
          on_failure = {
            slack = {
              recipient_id = "products-poc-slack-test"
              workspace_id = "T02DYEB3A"
              channel_id   = "C0CAB9Q6S2U"
            }
          }
        }
        pickup = {
          recipient_id = "products-poc-slack-test"
          # Existing web-app membership is managed by root; this grants pickup reads only.
          authorised_groups = {
            azure-aws-sso-integration-hub = "1622e2b4-9011-7000-b2fc-87228b7308cd"
          }
        }
      }
    }

    dms1981 = {
      "/" = {
        action = {
          name = "push-to-s3-with-hosted-pickup"
          push_to_s3_with_hosted_pickup = {
            destination_prefix = "pickup/"
            retention_days     = 7
          }
        }
        notifications = {}
      }
    }

    waquas-moj = {
      "/" = {
        action = {
          name = "push-to-s3-with-hosted-pickup"
          push_to_s3_with_hosted_pickup = {
            destination_prefix = "pickup/"
            retention_days     = 7
          }
        }
        notifications = {
          email = null
          slack = null
          teams = null
        }
      }
    }
  }
}