# TerraQueue - Root Variables

# -----------------------------------------------------------------------------
# General Configuration
# -----------------------------------------------------------------------------

variable "aws_region" {
  description = "AWS region for all resources"
  type        = string
  default     = "us-east-1"
}

variable "environment" {
  description = "Environment name (e.g., dev, staging, prod)"
  type        = string
  default     = "dev"

  validation {
    condition     = contains(["dev", "staging", "prod"], var.environment)
    error_message = "Environment must be one of: dev, staging, prod."
  }
}

variable "project_name" {
  description = "Project name used for resource naming and tagging"
  type        = string
  default     = "terraqueue"

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*$", var.project_name))
    error_message = "Project name must start with a letter and contain only lowercase letters, numbers, and hyphens."
  }
}

# -----------------------------------------------------------------------------
# Networking
# -----------------------------------------------------------------------------

variable "vpc_id" {
  description = "VPC ID where all resources will be deployed"
  type        = string
}

variable "database_subnet_ids" {
  description = "List of subnet IDs for the Aurora database (should be private subnets, minimum 2 for HA)"
  type        = list(string)

  validation {
    condition     = length(var.database_subnet_ids) >= 2
    error_message = "At least 2 subnet IDs are required for Aurora cluster high availability."
  }
}

variable "compute_subnet_ids" {
  description = "List of subnet IDs for ECS tasks (should be private subnets with NAT gateway access)"
  type        = list(string)

  validation {
    condition     = length(var.compute_subnet_ids) >= 1
    error_message = "At least 1 subnet ID is required for ECS tasks."
  }
}

variable "database_allowed_cidr_blocks" {
  description = "List of CIDR blocks allowed to access the database (in addition to ECS tasks)"
  type        = list(string)
  default     = []
}

variable "compute_allowed_security_group_ids" {
  description = "List of security group IDs that can access the ECS tasks"
  type        = list(string)
  default     = []
}

variable "compute_allowed_cidr_blocks" {
  description = "List of CIDR blocks that can access the ECS tasks"
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# Database Configuration
# -----------------------------------------------------------------------------

variable "database_name" {
  description = "Name of the default database to create"
  type        = string
  default     = "terraqueue"

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]*$", var.database_name))
    error_message = "Database name must start with a letter and contain only alphanumeric characters and underscores."
  }
}

variable "database_master_username" {
  description = "Master username for the database"
  type        = string
  default     = "terraqueue_admin"
  sensitive   = true

  validation {
    condition     = can(regex("^[a-zA-Z][a-zA-Z0-9_]*$", var.database_master_username))
    error_message = "Master username must start with a letter and contain only alphanumeric characters and underscores."
  }
}

variable "database_engine_version" {
  description = "Aurora PostgreSQL engine version"
  type        = string
  default     = "15.4"
}

variable "database_instance_class" {
  description = "Instance class for Aurora instances (use 'db.serverless' for Serverless v2)"
  type        = string
  default     = "db.serverless"
}

variable "database_instance_count" {
  description = "Number of Aurora instances (1 writer + N-1 readers)"
  type        = number
  default     = 2

  validation {
    condition     = var.database_instance_count >= 1 && var.database_instance_count <= 15
    error_message = "Instance count must be between 1 and 15."
  }
}

variable "database_serverless_min_capacity" {
  description = "Minimum ACU capacity for Serverless v2 (0.5 to 128)"
  type        = number
  default     = 0.5

  validation {
    condition     = var.database_serverless_min_capacity >= 0.5 && var.database_serverless_min_capacity <= 128
    error_message = "Serverless minimum capacity must be between 0.5 and 128 ACUs."
  }
}

variable "database_serverless_max_capacity" {
  description = "Maximum ACU capacity for Serverless v2 (0.5 to 128)"
  type        = number
  default     = 4

  validation {
    condition     = var.database_serverless_max_capacity >= 0.5 && var.database_serverless_max_capacity <= 128
    error_message = "Serverless maximum capacity must be between 0.5 and 128 ACUs."
  }
}

variable "database_backup_retention_period" {
  description = "Number of days to retain automated backups (1-35)"
  type        = number
  default     = 7

  validation {
    condition     = var.database_backup_retention_period >= 1 && var.database_backup_retention_period <= 35
    error_message = "Backup retention period must be between 1 and 35 days."
  }
}

variable "database_preferred_backup_window" {
  description = "Daily time range for automated backups (UTC, format: hh24:mi-hh24:mi)"
  type        = string
  default     = "03:00-04:00"
}

variable "database_preferred_maintenance_window" {
  description = "Weekly time range for maintenance (UTC, format: ddd:hh24:mi-ddd:hh24:mi)"
  type        = string
  default     = "sun:04:00-sun:05:00"
}

variable "database_deletion_protection" {
  description = "Enable deletion protection for the cluster"
  type        = bool
  default     = true
}

variable "database_skip_final_snapshot" {
  description = "Skip final snapshot when deleting the cluster"
  type        = bool
  default     = false
}

variable "database_iam_auth_enabled" {
  description = "Enable IAM database authentication"
  type        = bool
  default     = true
}

variable "database_storage_encrypted" {
  description = "Enable encryption at rest"
  type        = bool
  default     = true
}

variable "database_kms_key_id" {
  description = "KMS key ARN for database encryption at rest (if not specified, AWS managed key is used)"
  type        = string
  default     = null
}

variable "database_performance_insights_enabled" {
  description = "Enable Performance Insights"
  type        = bool
  default     = true
}

variable "database_performance_insights_retention" {
  description = "Retention period for Performance Insights (7 for free tier, 731 for paid)"
  type        = number
  default     = 7

  validation {
    condition     = contains([7, 31, 62, 93, 124, 155, 186, 217, 248, 279, 310, 341, 372, 403, 434, 465, 496, 527, 558, 589, 620, 651, 682, 713, 731], var.database_performance_insights_retention)
    error_message = "Performance Insights retention must be 7 (free tier) or a value from 31 to 731 days."
  }
}

variable "database_cloudwatch_logs_exports" {
  description = "List of log types to export to CloudWatch"
  type        = list(string)
  default     = ["postgresql"]
}

# -----------------------------------------------------------------------------
# Queue Configuration
# -----------------------------------------------------------------------------

variable "queue_name" {
  description = "Name of the SQS queue (will be prefixed with project_name-environment)"
  type        = string
  default     = "expense-processor"

  validation {
    condition     = can(regex("^[a-zA-Z0-9-_]+$", var.queue_name))
    error_message = "Queue name must contain only alphanumeric characters, hyphens, and underscores."
  }
}

variable "queue_visibility_timeout" {
  description = "The visibility timeout for the queue (0-43200 seconds)"
  type        = number
  default     = 300

  validation {
    condition     = var.queue_visibility_timeout >= 0 && var.queue_visibility_timeout <= 43200
    error_message = "Visibility timeout must be between 0 and 43200 seconds."
  }
}

variable "queue_message_retention" {
  description = "The number of seconds Amazon SQS retains a message (60-1209600 seconds)"
  type        = number
  default     = 1209600

  validation {
    condition     = var.queue_message_retention >= 60 && var.queue_message_retention <= 1209600
    error_message = "Message retention must be between 60 and 1209600 seconds (1 minute to 14 days)."
  }
}

variable "queue_max_message_size" {
  description = "The limit of how many bytes a message can contain (1024-262144 bytes)"
  type        = number
  default     = 262144

  validation {
    condition     = var.queue_max_message_size >= 1024 && var.queue_max_message_size <= 262144
    error_message = "Max message size must be between 1024 and 262144 bytes."
  }
}

variable "queue_delay_seconds" {
  description = "The time in seconds that the delivery of all messages in the queue will be delayed (0-900)"
  type        = number
  default     = 0

  validation {
    condition     = var.queue_delay_seconds >= 0 && var.queue_delay_seconds <= 900
    error_message = "Delay seconds must be between 0 and 900 seconds."
  }
}

variable "queue_receive_wait_time" {
  description = "The time for which a ReceiveMessage call will wait for a message to arrive (0-20 seconds)"
  type        = number
  default     = 20

  validation {
    condition     = var.queue_receive_wait_time >= 0 && var.queue_receive_wait_time <= 20
    error_message = "Receive wait time must be between 0 and 20 seconds."
  }
}

variable "queue_max_receive_count" {
  description = "Number of times a message is received before being moved to the DLQ (1-1000)"
  type        = number
  default     = 3

  validation {
    condition     = var.queue_max_receive_count >= 1 && var.queue_max_receive_count <= 1000
    error_message = "Max receive count must be between 1 and 1000."
  }
}

variable "queue_dlq_message_retention" {
  description = "Message retention for DLQ (60-1209600 seconds)"
  type        = number
  default     = 1209600

  validation {
    condition     = var.queue_dlq_message_retention >= 60 && var.queue_dlq_message_retention <= 1209600
    error_message = "DLQ message retention must be between 60 and 1209600 seconds."
  }
}

variable "queue_kms_key_id" {
  description = "KMS key ARN for queue encryption at rest (if not specified, AWS managed key is used)"
  type        = string
  default     = null
}

variable "queue_kms_data_key_reuse_period" {
  description = "The length of time in seconds for which Amazon SQS can reuse a data key (60-86400)"
  type        = number
  default     = 300

  validation {
    condition     = var.queue_kms_data_key_reuse_period >= 60 && var.queue_kms_data_key_reuse_period <= 86400
    error_message = "KMS data key reuse period must be between 60 and 86400 seconds."
  }
}

variable "queue_alarm_threshold" {
  description = "The threshold for the queue depth CloudWatch alarm"
  type        = number
  default     = 100

  validation {
    condition     = var.queue_alarm_threshold >= 1
    error_message = "Alarm threshold must be at least 1."
  }
}

variable "queue_alarm_evaluation_periods" {
  description = "The number of periods over which data is compared to the threshold"
  type        = number
  default     = 3

  validation {
    condition     = var.queue_alarm_evaluation_periods >= 1
    error_message = "Alarm evaluation periods must be at least 1."
  }
}

variable "queue_alarm_period" {
  description = "The period in seconds over which the statistic is applied"
  type        = number
  default     = 300

  validation {
    condition     = var.queue_alarm_period >= 60 && var.queue_alarm_period % 60 == 0
    error_message = "Alarm period must be at least 60 seconds and a multiple of 60."
  }
}

# -----------------------------------------------------------------------------
# Compute Configuration
# -----------------------------------------------------------------------------

variable "container_image" {
  description = "Docker image for the worker container (ECR URL or Docker Hub image)"
  type        = string
}

variable "container_port" {
  description = "Port exposed by the container (if any)"
  type        = number
  default     = 8080
}

variable "container_cpu" {
  description = "CPU units for the task (256, 512, 1024, 2048, 4096)"
  type        = number
  default     = 256

  validation {
    condition     = contains([256, 512, 1024, 2048, 4096, 8192, 16384], var.container_cpu)
    error_message = "Container CPU must be one of: 256, 512, 1024, 2048, 4096, 8192, 16384."
  }
}

variable "container_memory" {
  description = "Memory (in MiB) for the task"
  type        = number
  default     = 512

  validation {
    condition     = var.container_memory >= 512 && var.container_memory <= 122880
    error_message = "Container memory must be between 512 and 122880 MiB."
  }
}

variable "additional_environment_variables" {
  description = "Additional environment variables for the container (in addition to auto-configured DB and SQS variables)"
  type = list(object({
    name  = string
    value = string
  }))
  default = []
}

variable "ecs_desired_count" {
  description = "Desired number of ECS tasks"
  type        = number
  default     = 1

  validation {
    condition     = var.ecs_desired_count >= 0
    error_message = "Desired count must be non-negative."
  }
}

variable "ecs_deployment_minimum_healthy_percent" {
  description = "Minimum healthy percent during deployment"
  type        = number
  default     = 100

  validation {
    condition     = var.ecs_deployment_minimum_healthy_percent >= 0 && var.ecs_deployment_minimum_healthy_percent <= 200
    error_message = "Deployment minimum healthy percent must be between 0 and 200."
  }
}

variable "ecs_deployment_maximum_percent" {
  description = "Maximum percent during deployment"
  type        = number
  default     = 200

  validation {
    condition     = var.ecs_deployment_maximum_percent >= 100 && var.ecs_deployment_maximum_percent <= 400
    error_message = "Deployment maximum percent must be between 100 and 400."
  }
}

variable "ecs_enable_execute_command" {
  description = "Enable ECS Exec for debugging"
  type        = bool
  default     = true
}

variable "ecs_assign_public_ip" {
  description = "Assign public IP to ECS tasks (set to false for private subnets with NAT)"
  type        = bool
  default     = false
}

variable "ecs_enable_autoscaling" {
  description = "Enable auto-scaling based on SQS queue depth"
  type        = bool
  default     = true
}

variable "ecs_autoscaling_min_capacity" {
  description = "Minimum number of tasks for auto-scaling"
  type        = number
  default     = 1

  validation {
    condition     = var.ecs_autoscaling_min_capacity >= 0
    error_message = "Auto-scaling minimum capacity must be non-negative."
  }
}

variable "ecs_autoscaling_max_capacity" {
  description = "Maximum number of tasks for auto-scaling"
  type        = number
  default     = 10

  validation {
    condition     = var.ecs_autoscaling_max_capacity >= 1
    error_message = "Auto-scaling maximum capacity must be at least 1."
  }
}

variable "ecs_scale_up_threshold" {
  description = "Number of messages in queue to trigger scale up"
  type        = number
  default     = 10

  validation {
    condition     = var.ecs_scale_up_threshold >= 1
    error_message = "Scale up threshold must be at least 1."
  }
}

variable "ecs_scale_down_threshold" {
  description = "Number of messages in queue to trigger scale down"
  type        = number
  default     = 0

  validation {
    condition     = var.ecs_scale_down_threshold >= 0
    error_message = "Scale down threshold must be non-negative."
  }
}

variable "ecs_scale_up_cooldown" {
  description = "Cooldown period (in seconds) after a scale up action"
  type        = number
  default     = 60

  validation {
    condition     = var.ecs_scale_up_cooldown >= 0
    error_message = "Scale up cooldown must be non-negative."
  }
}

variable "ecs_scale_down_cooldown" {
  description = "Cooldown period (in seconds) after a scale down action"
  type        = number
  default     = 300

  validation {
    condition     = var.ecs_scale_down_cooldown >= 0
    error_message = "Scale down cooldown must be non-negative."
  }
}

variable "additional_task_role_policy_arns" {
  description = "Additional IAM policy ARNs to attach to the ECS task role"
  type        = list(string)
  default     = []
}

variable "additional_execution_role_policy_arns" {
  description = "Additional IAM policy ARNs to attach to the ECS execution role"
  type        = list(string)
  default     = []
}

variable "ecs_log_retention_days" {
  description = "CloudWatch log retention in days"
  type        = number
  default     = 30

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.ecs_log_retention_days)
    error_message = "Log retention must be one of the allowed CloudWatch Logs retention values."
  }
}

# -----------------------------------------------------------------------------
# Alerting
# -----------------------------------------------------------------------------

variable "alarm_sns_topic_arns" {
  description = "List of SNS topic ARNs to notify when CloudWatch alarms trigger"
  type        = list(string)
  default     = []
}

# -----------------------------------------------------------------------------
# Observability Dashboard
# -----------------------------------------------------------------------------

variable "dashboard_period" {
  description = "Default period for CloudWatch dashboard widgets in seconds"
  type        = number
  default     = 300

  validation {
    condition     = var.dashboard_period >= 60 && var.dashboard_period % 60 == 0
    error_message = "Dashboard period must be at least 60 seconds and a multiple of 60."
  }
}
