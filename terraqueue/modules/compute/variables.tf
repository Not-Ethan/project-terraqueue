# TerraQueue - Compute Module Variables

variable "project_name" {
  description = "Project name used for resource naming"
  type        = string
}

variable "environment" {
  description = "Environment name (e.g., dev, staging, prod)"
  type        = string
}

# Networking
variable "vpc_id" {
  description = "VPC ID where the ECS tasks will be deployed"
  type        = string
}

variable "subnet_ids" {
  description = "List of subnet IDs for ECS tasks (should be private subnets)"
  type        = list(string)

  validation {
    condition     = length(var.subnet_ids) >= 1
    error_message = "At least 1 subnet ID is required for ECS tasks."
  }
}

variable "allowed_security_group_ids" {
  description = "List of security group IDs that can access the ECS tasks"
  type        = list(string)
  default     = []
}

variable "allowed_cidr_blocks" {
  description = "List of CIDR blocks that can access the ECS tasks"
  type        = list(string)
  default     = []
}

# Container Configuration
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

variable "container_environment" {
  description = "Environment variables for the container"
  type = list(object({
    name  = string
    value = string
  }))
  default = []
}

variable "container_secrets" {
  description = "Secrets for the container (values should be Secrets Manager or SSM Parameter Store ARNs)"
  type = list(object({
    name      = string
    valueFrom = string
  }))
  default = []
}

# ECS Service Configuration
variable "desired_count" {
  description = "Desired number of ECS tasks"
  type        = number
  default     = 1

  validation {
    condition     = var.desired_count >= 0
    error_message = "Desired count must be non-negative."
  }
}

variable "deployment_minimum_healthy_percent" {
  description = "Minimum healthy percent during deployment"
  type        = number
  default     = 100

  validation {
    condition     = var.deployment_minimum_healthy_percent >= 0 && var.deployment_minimum_healthy_percent <= 200
    error_message = "Deployment minimum healthy percent must be between 0 and 200."
  }
}

variable "deployment_maximum_percent" {
  description = "Maximum percent during deployment"
  type        = number
  default     = 200

  validation {
    condition     = var.deployment_maximum_percent >= 100 && var.deployment_maximum_percent <= 400
    error_message = "Deployment maximum percent must be between 100 and 400."
  }
}

variable "enable_execute_command" {
  description = "Enable ECS Exec for debugging"
  type        = bool
  default     = true
}

variable "assign_public_ip" {
  description = "Assign public IP to ECS tasks (set to false for private subnets with NAT)"
  type        = bool
  default     = false
}

# Auto-scaling Configuration
variable "enable_autoscaling" {
  description = "Enable auto-scaling based on SQS queue depth"
  type        = bool
  default     = true
}

variable "queue_arn" {
  description = "ARN of the SQS queue for auto-scaling metrics"
  type        = string
  default     = ""
}

variable "queue_name" {
  description = "Name of the SQS queue for auto-scaling metrics"
  type        = string
  default     = ""
}

variable "autoscaling_min_capacity" {
  description = "Minimum number of tasks for auto-scaling"
  type        = number
  default     = 1

  validation {
    condition     = var.autoscaling_min_capacity >= 0
    error_message = "Auto-scaling minimum capacity must be non-negative."
  }
}

variable "autoscaling_max_capacity" {
  description = "Maximum number of tasks for auto-scaling"
  type        = number
  default     = 10

  validation {
    condition     = var.autoscaling_max_capacity >= 1
    error_message = "Auto-scaling maximum capacity must be at least 1."
  }
}

variable "scale_up_threshold" {
  description = "Number of messages in queue to trigger scale up"
  type        = number
  default     = 10

  validation {
    condition     = var.scale_up_threshold >= 1
    error_message = "Scale up threshold must be at least 1."
  }
}

variable "scale_down_threshold" {
  description = "Number of messages in queue to trigger scale down"
  type        = number
  default     = 0

  validation {
    condition     = var.scale_down_threshold >= 0
    error_message = "Scale down threshold must be non-negative."
  }
}

variable "scale_up_cooldown" {
  description = "Cooldown period (in seconds) after a scale up action"
  type        = number
  default     = 60

  validation {
    condition     = var.scale_up_cooldown >= 0
    error_message = "Scale up cooldown must be non-negative."
  }
}

variable "scale_down_cooldown" {
  description = "Cooldown period (in seconds) after a scale down action"
  type        = number
  default     = 300

  validation {
    condition     = var.scale_down_cooldown >= 0
    error_message = "Scale down cooldown must be non-negative."
  }
}

# IAM - Additional Policy ARNs
variable "task_role_policy_arns" {
  description = "Additional IAM policy ARNs to attach to the task role"
  type        = list(string)
  default     = []
}

variable "execution_role_policy_arns" {
  description = "Additional IAM policy ARNs to attach to the execution role"
  type        = list(string)
  default     = []
}

# Database Access (for task role permissions)
variable "database_secret_arn" {
  description = "ARN of the Secrets Manager secret containing database credentials"
  type        = string
  default     = ""
}

variable "database_kms_key_arn" {
  description = "ARN of the KMS key used for database encryption"
  type        = string
  default     = ""
}

# Logging
variable "log_retention_days" {
  description = "CloudWatch log retention in days"
  type        = number
  default     = 30

  validation {
    condition     = contains([1, 3, 5, 7, 14, 30, 60, 90, 120, 150, 180, 365, 400, 545, 731, 1096, 1827, 2192, 2557, 2922, 3288, 3653], var.log_retention_days)
    error_message = "Log retention must be one of the allowed CloudWatch Logs retention values."
  }
}

# Tags
variable "tags" {
  description = "Additional tags to apply to all resources"
  type        = map(string)
  default     = {}
}
