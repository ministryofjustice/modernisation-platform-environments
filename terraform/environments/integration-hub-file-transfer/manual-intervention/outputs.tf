output "ingest_queue_arn" {
  description = "SQS queue ARN receiving upstream investigation and failed completion events."
  value       = module.sqs_ingest.queue_arn
}

output "notify_queue_arn" {
  description = "SQS queue ARN batching FileManualInterventionRequired.v1 events for Slack notification."
  value       = module.sqs_notify.queue_arn
}

output "slack_notification_topic_arn" {
  description = "Encrypted SNS topic ARN wired to AWS Chatbot for operator Slack summaries."
  value       = module.sns_slack.topic_arn
}

output "idempotency_table_name" {
  description = "DynamoDB table name storing emitter and notifier idempotency leases."
  value       = module.dynamodb_manual_intervention.dynamodb_table_id
}
