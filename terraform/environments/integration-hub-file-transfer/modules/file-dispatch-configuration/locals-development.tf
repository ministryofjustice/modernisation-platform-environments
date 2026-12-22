locals {
  development = {
    products-poc = {
      "/uploads/" = {
        # The notification component retains the clean copy for this API trial.
        action = null
        failure_notifications = {
          email = null
          slack = {
            recipient_id = "products-poc-slack-test"
            workspace_id = "T02DYEB3A"   # Justice Digital
            channel_id   = "C0CAB9Q6S2U" # integration-hub-alerts
          }
          teams = null
        }
        pickup = {
          recipient_id     = "products-poc-slack-test"
          slack_team_id    = "T02DYEB3A"
          slack_channel_id = "C0CAB9Q6S2U"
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
        failure_notifications = {
          email = null
          slack = null
          teams = null
        }
      }
    }
  }
}