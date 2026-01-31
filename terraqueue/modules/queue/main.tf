# TerraQueue - Queue Module
# SQS queue with dead-letter queue, redrive policy, visibility timeout,
# KMS encryption, and CloudWatch alarm for queue depth monitoring

locals {
  name_prefix = "${var.project_name}-${var.environment}"

  common_tags = merge(var.tags, {
    Module = "queue"
  })
}

# -----------------------------------------------------------------------------
# Data Sources
# -----------------------------------------------------------------------------

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# -----------------------------------------------------------------------------
# KMS Key for Queue Encryption (optional - uses AWS managed key if not specified)
# -----------------------------------------------------------------------------

resource "aws_kms_key" "sqs" {
  count = var.kms_key_id == null ? 1 : 0

  description             = "KMS key for SQS queue encryption"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "Enable IAM User Permissions"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action   = "kms:*"
        Resource = "*"
      },
      {
        Sid    = "Allow SQS Service"
        Effect = "Allow"
        Principal = {
          Service = "sqs.amazonaws.com"
        }
        Action = [
          "kms:Encrypt",
          "kms:Decrypt",
          "kms:ReEncrypt*",
          "kms:GenerateDataKey*",
          "kms:DescribeKey"
        ]
        Resource = "*"
      },
      {
        Sid    = "Allow CloudWatch for Alarms"
        Effect = "Allow"
        Principal = {
          Service = "cloudwatch.amazonaws.com"
        }
        Action = [
          "kms:Decrypt",
          "kms:GenerateDataKey*"
        ]
        Resource = "*"
      }
    ]
  })

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-sqs-kms"
  })
}

resource "aws_kms_alias" "sqs" {
  count = var.kms_key_id == null ? 1 : 0

  name          = "alias/${local.name_prefix}-sqs"
  target_key_id = aws_kms_key.sqs[0].key_id
}

locals {
  kms_key_id = var.kms_key_id != null ? var.kms_key_id : aws_kms_key.sqs[0].arn
}

# -----------------------------------------------------------------------------
# Dead-Letter Queue (DLQ)
# -----------------------------------------------------------------------------

resource "aws_sqs_queue" "dlq" {
  name = "${local.name_prefix}-${var.queue_name}-dlq"

  # Message retention (keep failed messages for analysis)
  message_retention_seconds = var.dlq_message_retention_seconds

  # Encryption
  kms_master_key_id                 = local.kms_key_id
  kms_data_key_reuse_period_seconds = var.kms_data_key_reuse_period_seconds

  # SQS managed SSE as fallback (if KMS is not configured)
  sqs_managed_sse_enabled = var.kms_key_id == null ? false : null

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-${var.queue_name}-dlq"
    Type = "dead-letter-queue"
  })
}

# DLQ Queue Policy
resource "aws_sqs_queue_policy" "dlq" {
  queue_url = aws_sqs_queue.dlq.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowSameAccountAccess"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action = [
          "sqs:SendMessage",
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:GetQueueUrl"
        ]
        Resource = aws_sqs_queue.dlq.arn
      }
    ]
  })
}

# -----------------------------------------------------------------------------
# Main SQS Queue
# -----------------------------------------------------------------------------

resource "aws_sqs_queue" "main" {
  name = "${local.name_prefix}-${var.queue_name}"

  # Visibility timeout (how long a message is hidden after being received)
  visibility_timeout_seconds = var.visibility_timeout_seconds

  # Message retention (how long messages are kept in the queue)
  message_retention_seconds = var.message_retention_seconds

  # Maximum message size
  max_message_size = var.max_message_size

  # Delivery delay
  delay_seconds = var.delay_seconds

  # Long polling (reduces empty receives and costs)
  receive_wait_time_seconds = var.receive_wait_time_seconds

  # Redrive policy (send failed messages to DLQ)
  redrive_policy = jsonencode({
    deadLetterTargetArn = aws_sqs_queue.dlq.arn
    maxReceiveCount     = var.max_receive_count
  })

  # Encryption
  kms_master_key_id                 = local.kms_key_id
  kms_data_key_reuse_period_seconds = var.kms_data_key_reuse_period_seconds

  # SQS managed SSE as fallback (if KMS is not configured)
  sqs_managed_sse_enabled = var.kms_key_id == null ? false : null

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-${var.queue_name}"
    Type = "main-queue"
  })
}

# Main Queue Policy
resource "aws_sqs_queue_policy" "main" {
  queue_url = aws_sqs_queue.main.id

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Sid    = "AllowSameAccountAccess"
        Effect = "Allow"
        Principal = {
          AWS = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:root"
        }
        Action = [
          "sqs:SendMessage",
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "sqs:GetQueueUrl",
          "sqs:ChangeMessageVisibility"
        ]
        Resource = aws_sqs_queue.main.arn
      }
    ]
  })
}

# -----------------------------------------------------------------------------
# Redrive Allow Policy (allows main queue to send to DLQ)
# -----------------------------------------------------------------------------

resource "aws_sqs_queue_redrive_allow_policy" "dlq" {
  queue_url = aws_sqs_queue.dlq.id

  redrive_allow_policy = jsonencode({
    redrivePermission = "byQueue"
    sourceQueueArns   = [aws_sqs_queue.main.arn]
  })
}

# -----------------------------------------------------------------------------
# IAM Policy for Queue Access
# -----------------------------------------------------------------------------

resource "aws_iam_policy" "queue_send" {
  name        = "${local.name_prefix}-sqs-send"
  description = "Policy for sending messages to the SQS queue"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "sqs:SendMessage",
          "sqs:GetQueueUrl",
          "sqs:GetQueueAttributes"
        ]
        Resource = [
          aws_sqs_queue.main.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Encrypt",
          "kms:GenerateDataKey*"
        ]
        Resource = [local.kms_key_id]
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_policy" "queue_receive" {
  name        = "${local.name_prefix}-sqs-receive"
  description = "Policy for receiving and processing messages from the SQS queue"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueUrl",
          "sqs:GetQueueAttributes",
          "sqs:ChangeMessageVisibility"
        ]
        Resource = [
          aws_sqs_queue.main.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt"
        ]
        Resource = [local.kms_key_id]
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_policy" "dlq_access" {
  name        = "${local.name_prefix}-sqs-dlq-access"
  description = "Policy for accessing the dead-letter queue (for reprocessing failed messages)"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueUrl",
          "sqs:GetQueueAttributes",
          "sqs:SendMessage"
        ]
        Resource = [
          aws_sqs_queue.dlq.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt",
          "kms:Encrypt",
          "kms:GenerateDataKey*"
        ]
        Resource = [local.kms_key_id]
      }
    ]
  })

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# CloudWatch Alarms for Queue Monitoring
# -----------------------------------------------------------------------------

# Alarm for queue depth (number of messages in the main queue)
resource "aws_cloudwatch_metric_alarm" "queue_depth" {
  alarm_name          = "${local.name_prefix}-${var.queue_name}-queue-depth"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = var.alarm_evaluation_periods
  metric_name         = "ApproximateNumberOfMessagesVisible"
  namespace           = "AWS/SQS"
  period              = var.alarm_period_seconds
  statistic           = "Average"
  threshold           = var.alarm_threshold
  alarm_description   = "Queue depth exceeds ${var.alarm_threshold} messages"
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = aws_sqs_queue.main.name
  }

  alarm_actions = var.alarm_actions
  ok_actions    = var.ok_actions

  tags = local.common_tags
}

# Alarm for age of oldest message (indicates processing delays)
resource "aws_cloudwatch_metric_alarm" "oldest_message_age" {
  alarm_name          = "${local.name_prefix}-${var.queue_name}-oldest-message"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = var.alarm_evaluation_periods
  metric_name         = "ApproximateAgeOfOldestMessage"
  namespace           = "AWS/SQS"
  period              = var.alarm_period_seconds
  statistic           = "Maximum"
  threshold           = var.visibility_timeout_seconds * 3 # Alert if messages are older than 3x visibility timeout
  alarm_description   = "Age of oldest message exceeds ${var.visibility_timeout_seconds * 3} seconds"
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = aws_sqs_queue.main.name
  }

  alarm_actions = var.alarm_actions
  ok_actions    = var.ok_actions

  tags = local.common_tags
}

# Alarm for DLQ depth (indicates processing failures)
resource "aws_cloudwatch_metric_alarm" "dlq_depth" {
  alarm_name          = "${local.name_prefix}-${var.queue_name}-dlq-depth"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 1
  metric_name         = "ApproximateNumberOfMessagesVisible"
  namespace           = "AWS/SQS"
  period              = var.alarm_period_seconds
  statistic           = "Sum"
  threshold           = 0 # Alert on any message in DLQ
  alarm_description   = "Dead-letter queue has messages (indicates processing failures)"
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = aws_sqs_queue.dlq.name
  }

  alarm_actions = var.alarm_actions
  ok_actions    = var.ok_actions

  tags = local.common_tags
}

# Alarm for messages in flight (indicates slow consumers)
resource "aws_cloudwatch_metric_alarm" "messages_in_flight" {
  alarm_name          = "${local.name_prefix}-${var.queue_name}-in-flight"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = var.alarm_evaluation_periods
  metric_name         = "ApproximateNumberOfMessagesNotVisible"
  namespace           = "AWS/SQS"
  period              = var.alarm_period_seconds
  statistic           = "Average"
  threshold           = var.alarm_threshold * 2 # Alert if in-flight messages exceed 2x the queue depth threshold
  alarm_description   = "Messages in flight exceeds ${var.alarm_threshold * 2} (indicates slow consumers)"
  treat_missing_data  = "notBreaching"

  dimensions = {
    QueueName = aws_sqs_queue.main.name
  }

  alarm_actions = var.alarm_actions
  ok_actions    = var.ok_actions

  tags = local.common_tags
}
