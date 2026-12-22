locals {
  # Identical destinations may be shared; conflicting definitions for one ID must fail.
  slack_channels = {
    for slack in distinct([
      for destinations in local.route_destinations : destinations.slack if contains(keys(destinations), "slack")
      ]) : slack.recipient_id => {
      slack_team_id    = slack.workspace_id
      slack_channel_id = slack.channel_id
    }
  }
  slack_failure_recipients = { for id, channel in local.slack_channels : id => channel if var.environment == "development" }

  pickup_entries = flatten([
    for identity, prefixes in local.file_dispatch_prefixes[var.environment] : [
      for prefix, route in prefixes : {
        prefix            = "${identity}${prefix}"
        recipient_id      = route.notifications.slack.recipient_id
        authorised_groups = route.pickup.authorised_groups
      } if try(route.pickup, null) != null
    ]
  ])
  pickup_recipients = {
    for entry in local.pickup_entries : entry.recipient_id => merge(
      local.slack_channels[entry.recipient_id],
      { prefix = entry.prefix, authorised_groups = entry.authorised_groups }
    )
  }
}
