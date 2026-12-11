locals {
  pattern_name = "${local.application_name}-${local.component_name}"

  slack_destinations = {
    development = {
      slack_channel_id = "C0CAB9Q6S2U" # integration-hub-alerts
      slack_team_id    = "T02DYEB3A"   # Justice Digital
    }
    test = {
      slack_channel_id = "C0CEGV299DJ" # integration-hub-test-alerts
      slack_team_id    = "T02DYEB3A"   # Justice Digital
    }
    preproduction = null
    production    = null
  }

  slack_destination = local.slack_destinations[local.environment]
  slack_enabled     = local.slack_destination != null

  notify_batch_size              = 25
  notify_batching_window_seconds = 300
}
