locals {
  pattern_name       = "${local.application_name}-${local.component_name}"
  pickup_bucket_name = "${local.application_name}-pickup-${local.environment}-${data.aws_caller_identity.current.account_id}"
  recipients         = module.dispatch_configuration.pickup_recipients
  dispatch_receipts  = "${local.application_name}-${local.environment}-adapter-idempotency"
  pickup_topic_arns = { for id, name in module.dispatch_configuration.slack_pickup_topic_names :
    id => "arn:aws:sns:${data.aws_region.current.region}:${data.aws_caller_identity.current.account_id}:${name}"
  }
  portal_url = local.is-production ? "https://web.file-transfer.service.justice.gov.uk" : "https://web.${local.environment}.file-transfer.service.justice.gov.uk"
  routes = { for id, recipient in local.recipients : data.aws_secretsmanager_secret.dispatch[id].arn => {
    recipient_id           = id
    prefix                 = recipient.prefix
    notification_topic_arn = lookup(local.pickup_topic_arns, id, null)
    preference_parameter   = "/${local.application_name}/${local.environment}/pickup-notifications/${id}"
  } }
}