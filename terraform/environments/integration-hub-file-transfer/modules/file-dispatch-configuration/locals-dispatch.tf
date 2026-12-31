locals {
  file_dispatch_prefixes = {
    development   = local.development
    test          = local.test
    preproduction = local.preproduction
    production    = local.production
  }

  # Preserve the flat dispatch-secret contract; only recipient IDs belong there.
  dispatch_prefixes = {
    for identity, prefixes in local.file_dispatch_prefixes[var.environment] : identity => {
      for prefix, configuration in prefixes : prefix => merge({
        action = configuration.action
        notifications = merge(
          { email = null, slack = null, teams = null },
          { for method, destination in try(configuration.notifications.on_pickup_ready, {}) : method => destination.recipient_id if destination != null }
        )
        }, try(configuration.pickup, null) == null ? {} : {
        pickup_recipient_id = configuration.pickup.recipient_id
        }, contains(keys(local.failure_slack_routes), "${identity}${prefix}") ? {
        failure_notifications = { slack = local.failure_slack_routes["${identity}${prefix}"].recipient_id }
      } : {})
    }
  }

  entries = merge({}, [
    for identity, prefixes in local.file_dispatch_prefixes[var.environment] : {
      for source_prefix, configuration in prefixes :
      "${identity}${source_prefix}" => {
        identity      = identity
        source_prefix = source_prefix
        name_suffix   = join("-", compact(split("/", "${identity}${source_prefix}")))
        action        = configuration.action
      }
    }
  ]...)

  push_to_s3_destinations = [
    for entry in values(local.entries) : entry.action.push_to_s3
    if entry.action != null ? entry.action.name == "push-to-s3" : false
  ]

  push_to_sftp_destinations = [
    for entry in values(local.entries) : merge(
      {
        port       = 22
        write_mode = "posix"
      },
      entry.action.push_to_sftp,
    )
    if entry.action != null ? entry.action.name == "push-to-sftp" : false
  ]

  pickup_entries = flatten([
    for identity, prefixes in local.file_dispatch_prefixes[var.environment] : [
      for source_prefix, configuration in prefixes : {
        prefix = "${identity}${source_prefix}"
        slack  = try(configuration.notifications.on_pickup_ready.slack, null)
        pickup = configuration.pickup
      } if try(configuration.pickup, null) != null
    ]
  ])

  pickup_recipients = {
    for entry in local.pickup_entries : entry.pickup.recipient_id => {
      prefix            = entry.prefix
      authorised_groups = entry.pickup.authorised_groups
    }
  }

  pickup_channels = {
    for entry in local.pickup_entries : entry.pickup.recipient_id => {
      slack_channel_id = entry.slack.channel_id
      slack_team_id    = entry.slack.workspace_id
    } if entry.slack != null
  }
}
