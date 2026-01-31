# TerraQueue - Database Module Outputs

# -----------------------------------------------------------------------------
# Cluster Endpoints
# -----------------------------------------------------------------------------

output "cluster_endpoint" {
  description = "The cluster endpoint (writer endpoint) for Aurora PostgreSQL"
  value       = aws_rds_cluster.main.endpoint
}

output "reader_endpoint" {
  description = "The reader endpoint for Aurora PostgreSQL (load balanced across read replicas)"
  value       = aws_rds_cluster.main.reader_endpoint
}

output "cluster_port" {
  description = "The port number for the Aurora cluster"
  value       = aws_rds_cluster.main.port
}

# -----------------------------------------------------------------------------
# Cluster Identifiers
# -----------------------------------------------------------------------------

output "cluster_id" {
  description = "The Aurora cluster identifier"
  value       = aws_rds_cluster.main.id
}

output "cluster_identifier" {
  description = "The Aurora cluster identifier (name)"
  value       = aws_rds_cluster.main.cluster_identifier
}

output "cluster_resource_id" {
  description = "The Aurora cluster resource ID (used for IAM authentication)"
  value       = aws_rds_cluster.main.cluster_resource_id
}

output "cluster_arn" {
  description = "The ARN of the Aurora cluster"
  value       = aws_rds_cluster.main.arn
}

# -----------------------------------------------------------------------------
# Instance Information
# -----------------------------------------------------------------------------

output "instance_ids" {
  description = "List of Aurora instance identifiers"
  value       = aws_rds_cluster_instance.instances[*].id
}

output "instance_endpoints" {
  description = "List of Aurora instance endpoints"
  value       = aws_rds_cluster_instance.instances[*].endpoint
}

output "writer_instance_id" {
  description = "The ID of the writer instance"
  value       = aws_rds_cluster_instance.instances[0].id
}

# -----------------------------------------------------------------------------
# Database Configuration
# -----------------------------------------------------------------------------

output "database_name" {
  description = "The name of the default database"
  value       = aws_rds_cluster.main.database_name
}

output "master_username" {
  description = "The master username for the database"
  value       = aws_rds_cluster.main.master_username
  sensitive   = true
}

# -----------------------------------------------------------------------------
# Security
# -----------------------------------------------------------------------------

output "security_group_id" {
  description = "The security group ID for the Aurora cluster"
  value       = aws_security_group.aurora.id
}

output "security_group_arn" {
  description = "The ARN of the security group for the Aurora cluster"
  value       = aws_security_group.aurora.arn
}

output "db_subnet_group_name" {
  description = "The name of the DB subnet group"
  value       = aws_db_subnet_group.aurora.name
}

output "db_subnet_group_arn" {
  description = "The ARN of the DB subnet group"
  value       = aws_db_subnet_group.aurora.arn
}

# -----------------------------------------------------------------------------
# Encryption
# -----------------------------------------------------------------------------

output "kms_key_id" {
  description = "The KMS key ID used for encryption at rest"
  value       = local.kms_key_id
}

output "kms_key_arn" {
  description = "The KMS key ARN used for encryption at rest (if created by this module)"
  value       = var.kms_key_id == null && var.storage_encrypted ? aws_kms_key.aurora[0].arn : var.kms_key_id
}

# -----------------------------------------------------------------------------
# Secrets Manager
# -----------------------------------------------------------------------------

output "master_password_secret_arn" {
  description = "The ARN of the Secrets Manager secret containing the master password"
  value       = aws_secretsmanager_secret.db_master_password.arn
}

output "master_password_secret_name" {
  description = "The name of the Secrets Manager secret containing the master password"
  value       = aws_secretsmanager_secret.db_master_password.name
}

# -----------------------------------------------------------------------------
# IAM
# -----------------------------------------------------------------------------

output "db_access_policy_arn" {
  description = "The ARN of the IAM policy for database IAM authentication"
  value       = aws_iam_policy.db_access.arn
}

output "db_secret_access_policy_arn" {
  description = "The ARN of the IAM policy for accessing the master password secret"
  value       = aws_iam_policy.db_secret_access.arn
}

output "enhanced_monitoring_role_arn" {
  description = "The ARN of the IAM role for enhanced monitoring"
  value       = aws_iam_role.rds_enhanced_monitoring.arn
}

# -----------------------------------------------------------------------------
# CloudWatch
# -----------------------------------------------------------------------------

output "cloudwatch_log_groups" {
  description = "List of CloudWatch log groups for Aurora logs"
  value       = [for log in var.enabled_cloudwatch_logs_exports : "/aws/rds/cluster/${aws_rds_cluster.main.cluster_identifier}/${log}"]
}

output "cpu_alarm_arn" {
  description = "The ARN of the CPU utilization CloudWatch alarm"
  value       = aws_cloudwatch_metric_alarm.cpu_utilization.arn
}

output "memory_alarm_arn" {
  description = "The ARN of the freeable memory CloudWatch alarm"
  value       = aws_cloudwatch_metric_alarm.freeable_memory.arn
}

output "connections_alarm_arn" {
  description = "The ARN of the database connections CloudWatch alarm"
  value       = aws_cloudwatch_metric_alarm.database_connections.arn
}

# -----------------------------------------------------------------------------
# Connection String (for convenience, without password)
# -----------------------------------------------------------------------------

output "connection_string_template" {
  description = "PostgreSQL connection string template (password must be retrieved from Secrets Manager)"
  value       = "postgresql://${aws_rds_cluster.main.master_username}:<PASSWORD>@${aws_rds_cluster.main.endpoint}:${aws_rds_cluster.main.port}/${aws_rds_cluster.main.database_name}"
}

output "reader_connection_string_template" {
  description = "PostgreSQL reader connection string template (password must be retrieved from Secrets Manager)"
  value       = "postgresql://${aws_rds_cluster.main.master_username}:<PASSWORD>@${aws_rds_cluster.main.reader_endpoint}:${aws_rds_cluster.main.port}/${aws_rds_cluster.main.database_name}"
}
