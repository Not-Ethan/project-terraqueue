# TerraQueue - Root Module
# Expense processing queue with Aurora PostgreSQL, SQS, and ECS Fargate

terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }

  # Backend configuration placeholder
  # Uncomment and configure for remote state storage
  # backend "s3" {
  #   bucket         = "your-terraform-state-bucket"
  #   key            = "terraqueue/terraform.tfstate"
  #   region         = "us-east-1"
  #   encrypt        = true
  #   dynamodb_table = "terraform-state-lock"
  # }
}

provider "aws" {
  region = var.aws_region

  default_tags {
    tags = {
      Project     = var.project_name
      Environment = var.environment
      ManagedBy   = "terraform"
    }
  }
}

# Data source for current AWS account and region
data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# -----------------------------------------------------------------------------
# Local values for common configurations
# -----------------------------------------------------------------------------

locals {
  common_tags = {
    Project     = var.project_name
    Environment = var.environment
  }

  # Database connection environment variables for the worker container
  database_environment_variables = [
    {
      name  = "DB_HOST"
      value = module.database.cluster_endpoint
    },
    {
      name  = "DB_PORT"
      value = tostring(module.database.cluster_port)
    },
    {
      name  = "DB_NAME"
      value = module.database.database_name
    },
    {
      name  = "DB_USER"
      value = var.database_master_username
    },
    {
      name  = "DB_SSL_MODE"
      value = "require"
    }
  ]

  # Queue environment variables for the worker container
  queue_environment_variables = [
    {
      name  = "SQS_QUEUE_URL"
      value = module.queue.queue_url
    },
    {
      name  = "SQS_DLQ_URL"
      value = module.queue.dlq_url
    },
    {
      name  = "AWS_REGION"
      value = var.aws_region
    }
  ]

  # Combined environment variables for the container
  container_environment_variables = concat(
    local.database_environment_variables,
    local.queue_environment_variables,
    var.additional_environment_variables
  )

  # Container secrets (database password from Secrets Manager)
  container_secrets = [
    {
      name      = "DB_PASSWORD"
      valueFrom = module.database.master_password_secret_arn
    }
  ]
}

# -----------------------------------------------------------------------------
# Database Module - Aurora PostgreSQL
# -----------------------------------------------------------------------------

module "database" {
  source = "./modules/database"

  project_name = var.project_name
  environment  = var.environment

  # Networking
  vpc_id                     = var.vpc_id
  subnet_ids                 = var.database_subnet_ids
  allowed_security_group_ids = [module.compute.security_group_id]
  allowed_cidr_blocks        = var.database_allowed_cidr_blocks

  # Database Configuration
  database_name   = var.database_name
  master_username = var.database_master_username
  engine_version  = var.database_engine_version

  # Instance Configuration
  instance_class            = var.database_instance_class
  instance_count            = var.database_instance_count
  serverless_min_capacity   = var.database_serverless_min_capacity
  serverless_max_capacity   = var.database_serverless_max_capacity

  # Backup Configuration
  backup_retention_period       = var.database_backup_retention_period
  preferred_backup_window       = var.database_preferred_backup_window
  preferred_maintenance_window  = var.database_preferred_maintenance_window

  # Security Configuration
  deletion_protection                  = var.database_deletion_protection
  skip_final_snapshot                  = var.database_skip_final_snapshot
  iam_database_authentication_enabled  = var.database_iam_auth_enabled
  storage_encrypted                    = var.database_storage_encrypted
  kms_key_id                           = var.database_kms_key_id

  # Performance Insights
  performance_insights_enabled           = var.database_performance_insights_enabled
  performance_insights_retention_period  = var.database_performance_insights_retention

  # Monitoring
  enabled_cloudwatch_logs_exports = var.database_cloudwatch_logs_exports

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Queue Module - SQS with DLQ
# -----------------------------------------------------------------------------

module "queue" {
  source = "./modules/queue"

  project_name = var.project_name
  environment  = var.environment

  # Queue Configuration
  queue_name                 = var.queue_name
  visibility_timeout_seconds = var.queue_visibility_timeout
  message_retention_seconds  = var.queue_message_retention
  max_message_size           = var.queue_max_message_size
  delay_seconds              = var.queue_delay_seconds
  receive_wait_time_seconds  = var.queue_receive_wait_time

  # Dead-Letter Queue Configuration
  max_receive_count             = var.queue_max_receive_count
  dlq_message_retention_seconds = var.queue_dlq_message_retention

  # Encryption Configuration
  kms_key_id                        = var.queue_kms_key_id
  kms_data_key_reuse_period_seconds = var.queue_kms_data_key_reuse_period

  # CloudWatch Alarm Configuration
  alarm_threshold          = var.queue_alarm_threshold
  alarm_evaluation_periods = var.queue_alarm_evaluation_periods
  alarm_period_seconds     = var.queue_alarm_period
  alarm_actions            = var.alarm_sns_topic_arns
  ok_actions               = var.alarm_sns_topic_arns

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Compute Module - ECS Fargate
# -----------------------------------------------------------------------------

module "compute" {
  source = "./modules/compute"

  project_name = var.project_name
  environment  = var.environment

  # Networking
  vpc_id                     = var.vpc_id
  subnet_ids                 = var.compute_subnet_ids
  allowed_security_group_ids = var.compute_allowed_security_group_ids
  allowed_cidr_blocks        = var.compute_allowed_cidr_blocks

  # Container Configuration
  container_image       = var.container_image
  container_port        = var.container_port
  container_cpu         = var.container_cpu
  container_memory      = var.container_memory
  container_environment = local.container_environment_variables
  container_secrets     = local.container_secrets

  # ECS Service Configuration
  desired_count                       = var.ecs_desired_count
  deployment_minimum_healthy_percent  = var.ecs_deployment_minimum_healthy_percent
  deployment_maximum_percent          = var.ecs_deployment_maximum_percent
  enable_execute_command              = var.ecs_enable_execute_command
  assign_public_ip                    = var.ecs_assign_public_ip

  # Auto-scaling Configuration
  enable_autoscaling         = var.ecs_enable_autoscaling
  queue_arn                  = module.queue.queue_arn
  queue_name                 = module.queue.queue_name
  autoscaling_min_capacity   = var.ecs_autoscaling_min_capacity
  autoscaling_max_capacity   = var.ecs_autoscaling_max_capacity
  scale_up_threshold         = var.ecs_scale_up_threshold
  scale_down_threshold       = var.ecs_scale_down_threshold
  scale_up_cooldown          = var.ecs_scale_up_cooldown
  scale_down_cooldown        = var.ecs_scale_down_cooldown

  # IAM - Additional Policy ARNs
  task_role_policy_arns = concat(
    [
      module.queue.queue_receive_policy_arn,
      module.database.db_access_policy_arn,
      module.database.db_secret_access_policy_arn
    ],
    var.additional_task_role_policy_arns
  )
  execution_role_policy_arns = var.additional_execution_role_policy_arns

  # Database Access
  database_secret_arn   = module.database.master_password_secret_arn
  database_kms_key_arn  = module.database.kms_key_arn

  # Logging
  log_retention_days = var.ecs_log_retention_days

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# Observability Dashboard - CloudWatch
# -----------------------------------------------------------------------------

module "dashboard" {
  source = "./dashboards"

  project_name = var.project_name
  environment  = var.environment
  aws_region   = var.aws_region

  # Queue identifiers
  queue_name = module.queue.queue_name
  dlq_name   = module.queue.dlq_name

  # ECS identifiers
  ecs_cluster_name = module.compute.cluster_name
  ecs_service_name = module.compute.service_name

  # Database identifiers
  db_cluster_identifier  = module.database.cluster_identifier
  db_instance_identifier = module.database.writer_instance_id

  # Dashboard configuration
  dashboard_period = var.dashboard_period

  tags = local.common_tags
}
