locals {
  failure_slack_routes = merge({}, [
    for identity, prefixes in local.file_dispatch_prefixes[var.environment] : {
      for prefix, route in prefixes : "${identity}${prefix}" => route.notifications.on_failure.slack
      if try(route.notifications.on_failure.slack, null) != null
    }
  ]...)

  failure_channels = {
    for slack in distinct(values(local.failure_slack_routes)) : slack.recipient_id => {
      slack_team_id    = slack.workspace_id
      slack_channel_id = slack.channel_id
    }
  }
}
