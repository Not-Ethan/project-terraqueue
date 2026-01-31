# TerraQueue - Root Outputs

# -----------------------------------------------------------------------------
# Database Outputs
# -----------------------------------------------------------------------------

output "database_cluster_endpoint" {
  description = "Aurora PostgreSQL cluster endpoint (writer)"
  value       = module.database.cluster_endpoint
}

output "database_reader_endpoint" {
  description = "Aurora PostgreSQL reader endpoint (load balanced across read replicas)"
  value       = module.database.reader_endpoint
}

output "database_port" {
  description = "Aurora PostgreSQL port"
  value       = module.database.cluster_port
}

output "database_name" {
  description = "Name of the default database"
  value       = module.database.database_name
}

output "database_cluster_arn" {
  description = "ARN of the Aurora cluster"
  value       = module.database.cluster_arn
}

output "database_cluster_identifier" {
  description = "Aurora cluster identifier"
  value       = module.database.cluster_identifier
}

output "database_security_group_id" {
  description = "Security group ID for the Aurora cluster"
  value       = module.database.security_group_id
}

output "database_master_password_secret_arn" {
  description = "ARN of the Secrets Manager secret containing the database master password"
  value       = module.database.master_password_secret_arn
}

output "database_connection_string_template" {
  description = "PostgreSQL connection string template (password must be retrieved from Secrets Manager)"
  value       = module.database.connection_string_template
}

# -----------------------------------------------------------------------------
# Queue Outputs
# -----------------------------------------------------------------------------

output "queue_url" {
  description = "URL of the main SQS queue"
  value       = module.queue.queue_url
}

output "queue_arn" {
  description = "ARN of the main SQS queue"
  value       = module.queue.queue_arn
}

output "queue_name" {
  description = "Name of the main SQS queue"
  value       = module.queue.queue_name
}

output "dlq_url" {
  description = "URL of the dead-letter queue"
  value       = module.queue.dlq_url
}

output "dlq_arn" {
  description = "ARN of the dead-letter queue"
  value       = module.queue.dlq_arn
}

output "dlq_name" {
  description = "Name of the dead-letter queue"
  value       = module.queue.dlq_name
}

output "queue_kms_key_arn" {
  description = "KMS key ARN used for queue encryption"
  value       = module.queue.kms_key_arn
}

# -----------------------------------------------------------------------------
# Compute Outputs
# -----------------------------------------------------------------------------

output "ecs_cluster_arn" {
  description = "ARN of the ECS cluster"
  value       = module.compute.cluster_arn
}

output "ecs_cluster_name" {
  description = "Name of the ECS cluster"
  value       = module.compute.cluster_name
}

output "ecs_service_name" {
  description = "Name of the ECS service"
  value       = module.compute.service_name
}

output "ecs_service_arn" {
  description = "ARN of the ECS service"
  value       = module.compute.service_arn
}

output "ecs_task_definition_arn" {
  description = "ARN of the ECS task definition"
  value       = module.compute.task_definition_arn
}

output "ecs_task_role_arn" {
  description = "ARN of the ECS task role"
  value       = module.compute.task_role_arn
}

output "ecs_execution_role_arn" {
  description = "ARN of the ECS execution role"
  value       = module.compute.execution_role_arn
}

output "ecs_security_group_id" {
  description = "Security group ID for ECS tasks"
  value       = module.compute.security_group_id
}

output "ecs_log_group_name" {
  description = "CloudWatch log group name for ECS tasks"
  value       = module.compute.log_group_name
}

output "ecs_exec_command" {
  description = "AWS CLI command to exec into a running task (replace TASK_ID)"
  value       = module.compute.ecs_exec_command
}

# -----------------------------------------------------------------------------
# IAM Policy Outputs (for external integrations)
# -----------------------------------------------------------------------------

output "queue_send_policy_arn" {
  description = "IAM policy ARN for sending messages to the queue"
  value       = module.queue.queue_send_policy_arn
}

output "queue_receive_policy_arn" {
  description = "IAM policy ARN for receiving messages from the queue"
  value       = module.queue.queue_receive_policy_arn
}

output "database_access_policy_arn" {
  description = "IAM policy ARN for database IAM authentication"
  value       = module.database.db_access_policy_arn
}

output "database_secret_access_policy_arn" {
  description = "IAM policy ARN for accessing the database master password secret"
  value       = module.database.db_secret_access_policy_arn
}

# -----------------------------------------------------------------------------
# CloudWatch Alarm Outputs
# -----------------------------------------------------------------------------

output "queue_depth_alarm_arn" {
  description = "ARN of the CloudWatch alarm for queue depth"
  value       = module.queue.queue_depth_alarm_arn
}

output "dlq_depth_alarm_arn" {
  description = "ARN of the CloudWatch alarm for DLQ depth"
  value       = module.queue.dlq_depth_alarm_arn
}

output "database_cpu_alarm_arn" {
  description = "ARN of the CloudWatch alarm for database CPU utilization"
  value       = module.database.cpu_alarm_arn
}

output "ecs_cpu_alarm_arn" {
  description = "ARN of the CloudWatch alarm for ECS CPU utilization"
  value       = module.compute.cpu_alarm_arn
}

output "ecs_memory_alarm_arn" {
  description = "ARN of the CloudWatch alarm for ECS memory utilization"
  value       = module.compute.memory_alarm_arn
}

# -----------------------------------------------------------------------------
# Environment Variables for Local Development
# -----------------------------------------------------------------------------

output "worker_environment_variables" {
  description = "Environment variables needed for the worker (for local development/testing)"
  value = {
    # Database configuration
    DB_HOST     = module.database.cluster_endpoint
    DB_PORT     = tostring(module.database.cluster_port)
    DB_NAME     = module.database.database_name
    DB_USER     = var.database_master_username
    DB_SSL_MODE = "require"

    # Queue configuration
    SQS_QUEUE_URL = module.queue.queue_url
    SQS_DLQ_URL   = module.queue.dlq_url
    AWS_REGION    = var.aws_region

    # Note: DB_PASSWORD must be retrieved from Secrets Manager
    # Secret ARN: module.database.master_password_secret_arn
  }
  sensitive = true
}

output "secrets_manager_password_command" {
  description = "AWS CLI command to retrieve the database password from Secrets Manager"
  value       = "aws secretsmanager get-secret-value --secret-id ${module.database.master_password_secret_arn} --query SecretString --output text | jq -r .password"
}

# -----------------------------------------------------------------------------
# Observability Dashboard Outputs
# -----------------------------------------------------------------------------

output "dashboard_name" {
  description = "Name of the CloudWatch dashboard"
  value       = module.dashboard.dashboard_name
}

output "dashboard_arn" {
  description = "ARN of the CloudWatch dashboard"
  value       = module.dashboard.dashboard_arn
}

output "dashboard_url" {
  description = "URL to access the CloudWatch dashboard in the AWS Console"
  value       = module.dashboard.dashboard_url
}

# -----------------------------------------------------------------------------
# Summary Output
# -----------------------------------------------------------------------------

output "deployment_summary" {
  description = "Summary of deployed resources"
  value = {
    project     = var.project_name
    environment = var.environment
    region      = var.aws_region

    database = {
      endpoint   = module.database.cluster_endpoint
      reader     = module.database.reader_endpoint
      port       = module.database.cluster_port
      name       = module.database.database_name
    }

    queue = {
      url  = module.queue.queue_url
      name = module.queue.queue_name
      dlq  = module.queue.dlq_url
    }

    compute = {
      cluster = module.compute.cluster_name
      service = module.compute.service_name
      logs    = module.compute.log_group_name
    }

    dashboard = {
      name = module.dashboard.dashboard_name
      url  = module.dashboard.dashboard_url
    }
  }
}
