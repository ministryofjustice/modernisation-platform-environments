output "prefixes" {
  description = "File dispatch configuration grouped by transfer identity and source prefix."
  value       = local.dispatch_prefixes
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

}

output "slack_failure_topic_names" {
  description = "Maps each Slack recipient ID to the name of its SNS topic for failure notices."
  value = { for id, recipient in local.slack_failure_recipients : id =>
    "sender-failure-${lower(recipient.slack_team_id)}-${lower(recipient.slack_channel_id)}"
  }

  precondition {
    condition = length(distinct([
      for channel in local.slack_channels : "${channel.slack_team_id}/${channel.slack_channel_id}"
    ])) == length(local.slack_channels)
    error_message = "Use one recipient ID per Slack workspace/channel pair. Reference that ID from each authorised route."
  }
}

output "failure_notification_routes" {
  description = "Sender failure notification methods and their recipient IDs, keyed by route."
  value       = local.failure_notification_routes
}

output "shared_failure_recipients" {
  description = "Failure recipient for each pickup connection that uses the same workspace and channel."
  value       = local.shared_failure_recipients
}

output "slack_failure_only_channels" {
  description = "Failure destinations for root to subscribe when pickup does not already manage the channel."
  value = { for id, channel in local.slack_failure_recipients : id => channel
    if !contains(values(local.shared_failure_recipients), id)
  }
}
