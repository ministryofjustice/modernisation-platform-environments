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
    } if contains(["development", "test"], var.environment)
  }

  # A physical Slack channel has one Chatbot connection, even if its recipients have different IDs.
  pickup_channel_owners = {
    for id, channel in local.pickup_recipients : "${channel.slack_team_id}/${channel.slack_channel_id}" => id
  }
  shared_failure_recipients = {
    for id, channel in local.failure_channels :
    local.pickup_channel_owners["${channel.slack_team_id}/${channel.slack_channel_id}"] => id
    if contains(keys(local.pickup_channel_owners), "${channel.slack_team_id}/${channel.slack_channel_id}")
  }
}
