output "ingest_queue_arn" {
  description = "SQS queue ARN receiving upstream investigation and failed completion events."
  value       = module.sqs_ingest.queue_arn
}

output "idempotency_table_name" {
  description = "DynamoDB table name storing emitter idempotency leases."
  value       = module.dynamodb_manual_intervention.dynamodb_table_id
}
