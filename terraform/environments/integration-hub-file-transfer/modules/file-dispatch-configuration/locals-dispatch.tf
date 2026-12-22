locals {
  file_dispatch_prefixes = {
    development   = local.development
    test          = local.test
    preproduction = local.preproduction
    production    = local.production
  }

  # Secrets contain recipient IDs; delivery settings stay in Terraform.
  dispatch_prefixes = {
    for identity, prefixes in local.file_dispatch_prefixes[var.environment] : identity => {
      for prefix, configuration in prefixes : prefix => merge({
        action = configuration.action
        # Clean dispatch and the pickup worker use the original notification contract.
        notifications = { email = null, teams = null, slack = try(configuration.pickup.recipient_id, null) }
        }, contains(keys(local.failure_notification_routes), "${identity}${prefix}") ? {
        failure_notifications = local.failure_notification_routes["${identity}${prefix}"]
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

  route_destinations = merge({}, [
    for identity, prefixes in local.file_dispatch_prefixes[var.environment] : {
      for prefix, route in prefixes : "${identity}${prefix}" => {
        for method, destination in try(route.failure_notifications, {}) : method => destination if destination != null
      }
    }
  ]...)
  failure_notification_routes = { for prefix, destinations in local.route_destinations : prefix => {
    for method, destination in destinations : method => destination.recipient_id
    } if length(destinations) > 0
  }
}
