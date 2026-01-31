# TerraQueue - Queue Module Outputs

# -----------------------------------------------------------------------------
# Main Queue
# -----------------------------------------------------------------------------

output "queue_url" {
  description = "The URL of the main SQS queue"
  value       = aws_sqs_queue.main.url
}

output "queue_arn" {
  description = "The ARN of the main SQS queue"
  value       = aws_sqs_queue.main.arn
}

output "queue_name" {
  description = "The name of the main SQS queue"
  value       = aws_sqs_queue.main.name
}

output "queue_id" {
  description = "The ID of the main SQS queue (same as URL)"
  value       = aws_sqs_queue.main.id
}

# -----------------------------------------------------------------------------
# Dead-Letter Queue
# -----------------------------------------------------------------------------

output "dlq_url" {
  description = "The URL of the dead-letter queue"
  value       = aws_sqs_queue.dlq.url
}

output "dlq_arn" {
  description = "The ARN of the dead-letter queue"
  value       = aws_sqs_queue.dlq.arn
}

output "dlq_name" {
  description = "The name of the dead-letter queue"
  value       = aws_sqs_queue.dlq.name
}

output "dlq_id" {
  description = "The ID of the dead-letter queue (same as URL)"
  value       = aws_sqs_queue.dlq.id
}

# -----------------------------------------------------------------------------
# Queue Configuration
# -----------------------------------------------------------------------------

output "visibility_timeout_seconds" {
  description = "The visibility timeout configured for the main queue"
  value       = aws_sqs_queue.main.visibility_timeout_seconds
}

output "message_retention_seconds" {
  description = "The message retention period configured for the main queue"
  value       = aws_sqs_queue.main.message_retention_seconds
}

output "max_receive_count" {
  description = "The maximum number of receives before a message is sent to the DLQ"
  value       = var.max_receive_count
}

# -----------------------------------------------------------------------------
# Encryption
# -----------------------------------------------------------------------------

output "kms_key_id" {
  description = "The KMS key ID used for queue encryption"
  value       = local.kms_key_id
}

output "kms_key_arn" {
  description = "The KMS key ARN used for queue encryption (if created by this module)"
  value       = var.kms_key_id == null ? aws_kms_key.sqs[0].arn : var.kms_key_id
}

output "kms_key_alias" {
  description = "The KMS key alias (if created by this module)"
  value       = var.kms_key_id == null ? aws_kms_alias.sqs[0].name : null
}

# -----------------------------------------------------------------------------
# IAM Policies
# -----------------------------------------------------------------------------

output "queue_send_policy_arn" {
  description = "The ARN of the IAM policy for sending messages to the queue"
  value       = aws_iam_policy.queue_send.arn
}

output "queue_receive_policy_arn" {
  description = "The ARN of the IAM policy for receiving messages from the queue"
  value       = aws_iam_policy.queue_receive.arn
}

output "dlq_access_policy_arn" {
  description = "The ARN of the IAM policy for accessing the dead-letter queue"
  value       = aws_iam_policy.dlq_access.arn
}

# -----------------------------------------------------------------------------
# CloudWatch Alarms
# -----------------------------------------------------------------------------

output "queue_depth_alarm_arn" {
  description = "The ARN of the CloudWatch alarm for queue depth"
  value       = aws_cloudwatch_metric_alarm.queue_depth.arn
}

output "queue_depth_alarm_name" {
  description = "The name of the CloudWatch alarm for queue depth"
  value       = aws_cloudwatch_metric_alarm.queue_depth.alarm_name
}

output "oldest_message_alarm_arn" {
  description = "The ARN of the CloudWatch alarm for oldest message age"
  value       = aws_cloudwatch_metric_alarm.oldest_message_age.arn
}

output "dlq_depth_alarm_arn" {
  description = "The ARN of the CloudWatch alarm for DLQ depth"
  value       = aws_cloudwatch_metric_alarm.dlq_depth.arn
}

output "messages_in_flight_alarm_arn" {
  description = "The ARN of the CloudWatch alarm for messages in flight"
  value       = aws_cloudwatch_metric_alarm.messages_in_flight.arn
}

# -----------------------------------------------------------------------------
# Convenience Outputs for Integration
# -----------------------------------------------------------------------------

output "environment_variables" {
  description = "Environment variables for configuring workers to use this queue"
  value = {
    SQS_QUEUE_URL        = aws_sqs_queue.main.url
    SQS_QUEUE_ARN        = aws_sqs_queue.main.arn
    SQS_DLQ_URL          = aws_sqs_queue.dlq.url
    SQS_DLQ_ARN          = aws_sqs_queue.dlq.arn
    SQS_KMS_KEY_ID       = local.kms_key_id
    SQS_REGION           = data.aws_region.current.name
    SQS_VISIBILITY_TIMEOUT = tostring(aws_sqs_queue.main.visibility_timeout_seconds)
  }
}
