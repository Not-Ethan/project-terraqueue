# TerraQueue - Compute Module Outputs

# -----------------------------------------------------------------------------
# ECS Cluster
# -----------------------------------------------------------------------------

output "cluster_arn" {
  description = "The ARN of the ECS cluster"
  value       = aws_ecs_cluster.main.arn
}

output "cluster_id" {
  description = "The ID of the ECS cluster"
  value       = aws_ecs_cluster.main.id
}

output "cluster_name" {
  description = "The name of the ECS cluster"
  value       = aws_ecs_cluster.main.name
}

# -----------------------------------------------------------------------------
# ECS Service
# -----------------------------------------------------------------------------

output "service_id" {
  description = "The ID of the ECS service"
  value       = aws_ecs_service.worker.id
}

output "service_name" {
  description = "The name of the ECS service"
  value       = aws_ecs_service.worker.name
}

output "service_arn" {
  description = "The ARN of the ECS service"
  value       = aws_ecs_service.worker.id
}

# -----------------------------------------------------------------------------
# ECS Task Definition
# -----------------------------------------------------------------------------

output "task_definition_arn" {
  description = "The ARN of the ECS task definition"
  value       = aws_ecs_task_definition.worker.arn
}

output "task_definition_family" {
  description = "The family of the ECS task definition"
  value       = aws_ecs_task_definition.worker.family
}

output "task_definition_revision" {
  description = "The revision of the ECS task definition"
  value       = aws_ecs_task_definition.worker.revision
}

# -----------------------------------------------------------------------------
# IAM Roles
# -----------------------------------------------------------------------------

output "task_role_arn" {
  description = "The ARN of the ECS task role"
  value       = aws_iam_role.ecs_task.arn
}

output "task_role_name" {
  description = "The name of the ECS task role"
  value       = aws_iam_role.ecs_task.name
}

output "execution_role_arn" {
  description = "The ARN of the ECS execution role"
  value       = aws_iam_role.ecs_execution.arn
}

output "execution_role_name" {
  description = "The name of the ECS execution role"
  value       = aws_iam_role.ecs_execution.name
}

# -----------------------------------------------------------------------------
# Security Group
# -----------------------------------------------------------------------------

output "security_group_id" {
  description = "The ID of the security group for ECS tasks"
  value       = aws_security_group.ecs_tasks.id
}

output "security_group_arn" {
  description = "The ARN of the security group for ECS tasks"
  value       = aws_security_group.ecs_tasks.arn
}

# -----------------------------------------------------------------------------
# CloudWatch
# -----------------------------------------------------------------------------

output "log_group_name" {
  description = "The name of the CloudWatch log group for ECS tasks"
  value       = aws_cloudwatch_log_group.ecs.name
}

output "log_group_arn" {
  description = "The ARN of the CloudWatch log group for ECS tasks"
  value       = aws_cloudwatch_log_group.ecs.arn
}

output "cpu_alarm_arn" {
  description = "The ARN of the CPU utilization CloudWatch alarm"
  value       = aws_cloudwatch_metric_alarm.cpu_utilization.arn
}

output "memory_alarm_arn" {
  description = "The ARN of the memory utilization CloudWatch alarm"
  value       = aws_cloudwatch_metric_alarm.memory_utilization.arn
}

output "running_tasks_alarm_arn" {
  description = "The ARN of the running tasks CloudWatch alarm"
  value       = aws_cloudwatch_metric_alarm.running_task_count.arn
}

# -----------------------------------------------------------------------------
# Auto Scaling
# -----------------------------------------------------------------------------

output "autoscaling_target_id" {
  description = "The ID of the auto-scaling target"
  value       = var.enable_autoscaling ? aws_appautoscaling_target.ecs[0].id : null
}

output "scale_up_alarm_arn" {
  description = "The ARN of the scale up CloudWatch alarm"
  value       = var.enable_autoscaling && var.queue_name != "" ? aws_cloudwatch_metric_alarm.scale_up[0].arn : null
}

output "scale_down_alarm_arn" {
  description = "The ARN of the scale down CloudWatch alarm"
  value       = var.enable_autoscaling && var.queue_name != "" ? aws_cloudwatch_metric_alarm.scale_down[0].arn : null
}

# -----------------------------------------------------------------------------
# Convenience Outputs for Integration
# -----------------------------------------------------------------------------

output "environment_variables" {
  description = "Environment variables for configuring workers"
  value = {
    ECS_CLUSTER_NAME    = aws_ecs_cluster.main.name
    ECS_SERVICE_NAME    = aws_ecs_service.worker.name
    ECS_TASK_ROLE_ARN   = aws_iam_role.ecs_task.arn
    AWS_REGION          = data.aws_region.current.name
    CLOUDWATCH_LOG_GROUP = aws_cloudwatch_log_group.ecs.name
  }
}

output "ecs_exec_command" {
  description = "AWS CLI command to exec into a running task (replace TASK_ID)"
  value       = var.enable_execute_command ? "aws ecs execute-command --cluster ${aws_ecs_cluster.main.name} --task TASK_ID --container worker --interactive --command /bin/sh" : null
}
