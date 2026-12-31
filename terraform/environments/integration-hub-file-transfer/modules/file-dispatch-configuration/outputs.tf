output "prefixes" {
  description = "File dispatch configuration grouped by transfer identity and source prefix."
  value       = local.dispatch_prefixes

  precondition {
    condition = alltrue(flatten([
      for routes in local.file_dispatch_prefixes[var.environment] : [
        for route in routes : try(route.notifications.on_pickup_ready, null) == null || try(route.pickup, null) != null
      ]
    ]))
    error_message = "A route with notifications.on_pickup_ready must also define a pickup block."
  }
}

output "entries" {
  description = "File dispatch entries keyed by transfer identity and source prefix."
  value       = local.entries

  precondition {
    condition = alltrue([
      for entry in values(local.entries) :
      can(regex("^[a-z0-9]+(-[a-z0-9]+)*$", entry.name_suffix))
    ])
    error_message = "Dispatch identity and source prefix must produce a lowercase kebab-case resource name."
  }

  precondition {
    condition     = length(distinct([for entry in values(local.entries) : entry.name_suffix])) == length(local.entries)
    error_message = "Dispatch identity and source prefix must produce unique resource names."
  }

  precondition {
    condition = alltrue([
      for destination in local.push_to_s3_destinations :
      can(regex("^[0-9]{12}$", destination.destination_account_id))
    ])
    error_message = "push-to-s3 destinations require destination_account_id as a 12-digit AWS account ID string."
  }

  precondition {
    condition = alltrue([
      for destination in local.push_to_sftp_destinations :
      destination.destination_prefix == "" || (
        can(regex("^([^/\\\\\\x00-\\x1f\\x7f]+/)+$", destination.destination_prefix)) &&
        !contains(split("/", destination.destination_prefix), ".") &&
        !contains(split("/", destination.destination_prefix), "..")
      )
    ])
    error_message = "SFTP destination_prefix must be empty or a safe relative directory ending in '/'."
  }

  precondition {
    condition = alltrue([
      for destination in local.push_to_sftp_destinations :
      length(destination.destination_cidr_blocks) > 0 &&
      alltrue([
        for cidr in destination.destination_cidr_blocks :
        can(cidrnetmask(cidr)) ? cidrnetmask(cidr) != "0.0.0.0" : false
      ]) &&
      destination.port >= 1 &&
      destination.port <= 65535 &&
      floor(destination.port) == destination.port &&
      contains(["posix", "direct"], destination.write_mode) &&
      length(destination.host_public_keys) > 0
    ])
    error_message = "SFTP destinations require explicit non-/0 IPv4 CIDRs, a valid integer TCP port, write_mode ('posix' or 'direct') and trusted host_public_keys."
  }
}

output "pickup_recipients" {
  description = "Slack pickup destinations keyed by the stable recipient directory name."
  value       = local.pickup_recipients

  precondition {
    condition = alltrue([
      for entry in local.pickup_entries : entry.slack.recipient_id == entry.pickup.recipient_id
    ])
    error_message = "The Slack dispatch destination must match its pickup recipient ID."
  }
}

output "slack_failure_topic_names" {
  description = "Sender failure SNS topic names, keyed by Slack recipient ID."
  value = { for id, channel in local.failure_channels : id =>
    "sender-failure-${lower(channel.slack_team_id)}-${lower(channel.slack_channel_id)}"
  }

  precondition {
    condition     = length(distinct(values(local.failure_channels))) == length(local.failure_channels)
    error_message = "Use one failure recipient ID per Slack workspace/channel pair."
  }
}

output "slack_pickup_topic_names" {
  description = "Pickup-ready SNS topic names, keyed by pickup recipient ID."
  value = { for id in keys(local.pickup_recipients) :
    id => "integration-hub-file-transfer-pull-from-presigned-url-${id}-slack"
  }
}

output "slack_channels" {
  description = "One connection per workspace/channel pair, with the recipients whose topics it subscribes to."
  value = {
    for channel in distinct(concat(
      [for r in local.pickup_recipients : { slack_team_id = r.slack_team_id, slack_channel_id = r.slack_channel_id }],
      values(local.failure_channels),
      )) : "${channel.slack_team_id}/${channel.slack_channel_id}" => {
      slack_team_id    = channel.slack_team_id
      slack_channel_id = channel.slack_channel_id
      pickup_ids       = [for id, r in local.pickup_recipients : id if r.slack_team_id == channel.slack_team_id && r.slack_channel_id == channel.slack_channel_id]
      failure_ids      = [for id, r in local.failure_channels : id if r == channel]
    }
  }
}
