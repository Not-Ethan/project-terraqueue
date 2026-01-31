# TerraQueue - Queue Module Variables

variable "project_name" {
  description = "Project name used for resource naming"
  type        = string
}

variable "environment" {
  description = "Environment name (e.g., dev, staging, prod)"
  type        = string
}

# Queue Configuration
variable "queue_name" {
  description = "Name of the SQS queue (will be prefixed with project_name-environment)"
  type        = string
  default     = "expense-processor"

  validation {
    condition     = can(regex("^[a-zA-Z0-9-_]+$", var.queue_name))
    error_message = "Queue name must contain only alphanumeric characters, hyphens, and underscores."
  }
}

variable "visibility_timeout_seconds" {
  description = "The visibility timeout for the queue (0-43200 seconds)"
  type        = number
  default     = 300

  validation {
    condition     = var.visibility_timeout_seconds >= 0 && var.visibility_timeout_seconds <= 43200
    error_message = "Visibility timeout must be between 0 and 43200 seconds."
  }
}

variable "message_retention_seconds" {
  description = "The number of seconds Amazon SQS retains a message (60-1209600 seconds)"
  type        = number
  default     = 1209600 # 14 days (maximum)

  validation {
    condition     = var.message_retention_seconds >= 60 && var.message_retention_seconds <= 1209600
    error_message = "Message retention must be between 60 and 1209600 seconds (1 minute to 14 days)."
  }
}

variable "max_message_size" {
  description = "The limit of how many bytes a message can contain (1024-262144 bytes)"
  type        = number
  default     = 262144 # 256 KB

  validation {
    condition     = var.max_message_size >= 1024 && var.max_message_size <= 262144
    error_message = "Max message size must be between 1024 and 262144 bytes."
  }
}

variable "delay_seconds" {
  description = "The time in seconds that the delivery of all messages in the queue will be delayed (0-900)"
  type        = number
  default     = 0

  validation {
    condition     = var.delay_seconds >= 0 && var.delay_seconds <= 900
    error_message = "Delay seconds must be between 0 and 900 seconds."
  }
}

variable "receive_wait_time_seconds" {
  description = "The time for which a ReceiveMessage call will wait for a message to arrive (0-20 seconds)"
  type        = number
  default     = 20 # Long polling

  validation {
    condition     = var.receive_wait_time_seconds >= 0 && var.receive_wait_time_seconds <= 20
    error_message = "Receive wait time must be between 0 and 20 seconds."
  }
}

# Dead-Letter Queue Configuration
variable "max_receive_count" {
  description = "Number of times a message is received before being moved to the DLQ (1-1000)"
  type        = number
  default     = 3

  validation {
    condition     = var.max_receive_count >= 1 && var.max_receive_count <= 1000
    error_message = "Max receive count must be between 1 and 1000."
  }
}

variable "dlq_message_retention_seconds" {
  description = "Message retention for DLQ (60-1209600 seconds)"
  type        = number
  default     = 1209600 # 14 days (maximum)

  validation {
    condition     = var.dlq_message_retention_seconds >= 60 && var.dlq_message_retention_seconds <= 1209600
    error_message = "DLQ message retention must be between 60 and 1209600 seconds."
  }
}

# Encryption Configuration
variable "kms_key_id" {
  description = "KMS key ARN for encryption at rest (if not specified, AWS managed key is used)"
  type        = string
  default     = null
}

variable "kms_data_key_reuse_period_seconds" {
  description = "The length of time in seconds for which Amazon SQS can reuse a data key (60-86400)"
  type        = number
  default     = 300

  validation {
    condition     = var.kms_data_key_reuse_period_seconds >= 60 && var.kms_data_key_reuse_period_seconds <= 86400
    error_message = "KMS data key reuse period must be between 60 and 86400 seconds."
  }
}

# CloudWatch Alarm Configuration
variable "alarm_threshold" {
  description = "The threshold for the queue depth CloudWatch alarm"
  type        = number
  default     = 100

  validation {
    condition     = var.alarm_threshold >= 1
    error_message = "Alarm threshold must be at least 1."
  }
}

variable "alarm_evaluation_periods" {
  description = "The number of periods over which data is compared to the threshold"
  type        = number
  default     = 3

  validation {
    condition     = var.alarm_evaluation_periods >= 1
    error_message = "Alarm evaluation periods must be at least 1."
  }
}

variable "alarm_period_seconds" {
  description = "The period in seconds over which the statistic is applied (must be 60, 300, or a multiple of 60)"
  type        = number
  default     = 300

  validation {
    condition     = var.alarm_period_seconds >= 60 && var.alarm_period_seconds % 60 == 0
    error_message = "Alarm period must be at least 60 seconds and a multiple of 60."
  }
}

variable "alarm_actions" {
  description = "List of ARNs to notify when alarm transitions to ALARM state (e.g., SNS topic ARNs)"
  type        = list(string)
  default     = []
}

variable "ok_actions" {
  description = "List of ARNs to notify when alarm transitions to OK state"
  type        = list(string)
  default     = []
}

# Tags
variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
