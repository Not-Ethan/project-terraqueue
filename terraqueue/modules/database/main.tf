# TerraQueue - Database Module
# Aurora PostgreSQL cluster with read replica, IAM auth, encryption at rest, and automated backups

locals {
  name_prefix = "${var.project_name}-${var.environment}"

  common_tags = merge(var.tags, {
    Module = "database"
  })
}

# -----------------------------------------------------------------------------
# Data Sources
# -----------------------------------------------------------------------------

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

# -----------------------------------------------------------------------------
# Random Password for Master User
# -----------------------------------------------------------------------------

resource "random_password" "master_password" {
  length           = 32
  special          = true
  override_special = "!#$%&*()-_=+[]{}<>:?"
}

# -----------------------------------------------------------------------------
# AWS Secrets Manager - Store Master Password
# -----------------------------------------------------------------------------

resource "aws_secretsmanager_secret" "db_master_password" {
  name                    = "${local.name_prefix}-aurora-master-password"
  description             = "Master password for Aurora PostgreSQL cluster"
  recovery_window_in_days = 7

  tags = local.common_tags
}

resource "aws_secretsmanager_secret_version" "db_master_password" {
  secret_id = aws_secretsmanager_secret.db_master_password.id
  secret_string = jsonencode({
    username = var.master_username
    password = random_password.master_password.result
    host     = aws_rds_cluster.main.endpoint
    port     = aws_rds_cluster.main.port
    database = var.database_name
  })

  depends_on = [aws_rds_cluster.main]
}

# -----------------------------------------------------------------------------
# KMS Key for Encryption at Rest (optional - uses AWS managed key if not specified)
# -----------------------------------------------------------------------------

resource "aws_kms_key" "aurora" {
  count = var.kms_key_id == null ? 1 : 0

  description             = "KMS key for Aurora PostgreSQL encryption at rest"
  deletion_window_in_days = 7
  enable_key_rotation     = true

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-aurora-kms"
  })
}

resource "aws_kms_alias" "aurora" {
  count = var.kms_key_id == null ? 1 : 0

  name          = "alias/${local.name_prefix}-aurora"
  target_key_id = aws_kms_key.aurora[0].key_id
}

locals {
  kms_key_id = var.kms_key_id != null ? var.kms_key_id : (var.storage_encrypted ? aws_kms_key.aurora[0].arn : null)
}

# -----------------------------------------------------------------------------
# Security Group
# -----------------------------------------------------------------------------

resource "aws_security_group" "aurora" {
  name        = "${local.name_prefix}-aurora-sg"
  description = "Security group for Aurora PostgreSQL cluster"
  vpc_id      = var.vpc_id

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-aurora-sg"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# Ingress rules for allowed security groups
resource "aws_security_group_rule" "aurora_ingress_sg" {
  count = length(var.allowed_security_group_ids)

  type                     = "ingress"
  from_port                = 5432
  to_port                  = 5432
  protocol                 = "tcp"
  source_security_group_id = var.allowed_security_group_ids[count.index]
  security_group_id        = aws_security_group.aurora.id
  description              = "PostgreSQL access from allowed security group"
}

# Ingress rules for allowed CIDR blocks
resource "aws_security_group_rule" "aurora_ingress_cidr" {
  count = length(var.allowed_cidr_blocks) > 0 ? 1 : 0

  type              = "ingress"
  from_port         = 5432
  to_port           = 5432
  protocol          = "tcp"
  cidr_blocks       = var.allowed_cidr_blocks
  security_group_id = aws_security_group.aurora.id
  description       = "PostgreSQL access from allowed CIDR blocks"
}

# Egress rule (allow all outbound)
resource "aws_security_group_rule" "aurora_egress" {
  type              = "egress"
  from_port         = 0
  to_port           = 0
  protocol          = "-1"
  cidr_blocks       = ["0.0.0.0/0"]
  security_group_id = aws_security_group.aurora.id
  description       = "Allow all outbound traffic"
}

# -----------------------------------------------------------------------------
# DB Subnet Group
# -----------------------------------------------------------------------------

resource "aws_db_subnet_group" "aurora" {
  name        = "${local.name_prefix}-aurora-subnet-group"
  description = "Subnet group for Aurora PostgreSQL cluster"
  subnet_ids  = var.subnet_ids

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-aurora-subnet-group"
  })
}

# -----------------------------------------------------------------------------
# DB Parameter Group (Cluster-level)
# -----------------------------------------------------------------------------

resource "aws_rds_cluster_parameter_group" "aurora" {
  name        = "${local.name_prefix}-aurora-cluster-params"
  family      = "aurora-postgresql15"
  description = "Cluster parameter group for Aurora PostgreSQL 15"

  # Enable logical replication for CDC if needed
  parameter {
    name  = "rds.logical_replication"
    value = "1"
  }

  # Log slow queries
  parameter {
    name  = "log_min_duration_statement"
    value = "1000" # Log queries taking more than 1 second
  }

  # Enable query logging for debugging
  parameter {
    name  = "log_statement"
    value = "ddl"
  }

  # Connection settings
  parameter {
    name  = "shared_preload_libraries"
    value = "pg_stat_statements"
  }

  # Track query statistics
  parameter {
    name  = "pg_stat_statements.track"
    value = "all"
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-aurora-cluster-params"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# -----------------------------------------------------------------------------
# DB Parameter Group (Instance-level)
# -----------------------------------------------------------------------------

resource "aws_db_parameter_group" "aurora" {
  name        = "${local.name_prefix}-aurora-instance-params"
  family      = "aurora-postgresql15"
  description = "Instance parameter group for Aurora PostgreSQL 15"

  # Log disconnections for debugging
  parameter {
    name  = "log_disconnections"
    value = "1"
  }

  # Log connections for auditing
  parameter {
    name  = "log_connections"
    value = "1"
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-aurora-instance-params"
  })

  lifecycle {
    create_before_destroy = true
  }
}

# -----------------------------------------------------------------------------
# Aurora PostgreSQL Cluster
# -----------------------------------------------------------------------------

resource "aws_rds_cluster" "main" {
  cluster_identifier = "${local.name_prefix}-aurora-cluster"
  engine             = "aurora-postgresql"
  engine_mode        = "provisioned"
  engine_version     = var.engine_version
  database_name      = var.database_name

  # Authentication
  master_username                     = var.master_username
  master_password                     = random_password.master_password.result
  iam_database_authentication_enabled = var.iam_database_authentication_enabled

  # Networking
  db_subnet_group_name   = aws_db_subnet_group.aurora.name
  vpc_security_group_ids = [aws_security_group.aurora.id]
  port                   = 5432

  # Parameter groups
  db_cluster_parameter_group_name = aws_rds_cluster_parameter_group.aurora.name

  # Storage encryption
  storage_encrypted = var.storage_encrypted
  kms_key_id        = local.kms_key_id

  # Backup configuration
  backup_retention_period      = var.backup_retention_period
  preferred_backup_window      = var.preferred_backup_window
  preferred_maintenance_window = var.preferred_maintenance_window
  copy_tags_to_snapshot        = true

  # Deletion protection
  deletion_protection       = var.deletion_protection
  skip_final_snapshot       = var.skip_final_snapshot
  final_snapshot_identifier = var.skip_final_snapshot ? null : "${local.name_prefix}-aurora-final-snapshot"

  # CloudWatch logs
  enabled_cloudwatch_logs_exports = var.enabled_cloudwatch_logs_exports

  # Serverless v2 scaling configuration
  dynamic "serverlessv2_scaling_configuration" {
    for_each = var.instance_class == "db.serverless" ? [1] : []
    content {
      min_capacity = var.serverless_min_capacity
      max_capacity = var.serverless_max_capacity
    }
  }

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-aurora-cluster"
  })

  lifecycle {
    ignore_changes = [
      master_password,
      availability_zones,
    ]
  }
}

# -----------------------------------------------------------------------------
# Aurora PostgreSQL Instances (Writer + Readers)
# -----------------------------------------------------------------------------

resource "aws_rds_cluster_instance" "instances" {
  count = var.instance_count

  identifier         = "${local.name_prefix}-aurora-instance-${count.index}"
  cluster_identifier = aws_rds_cluster.main.id
  instance_class     = var.instance_class
  engine             = aws_rds_cluster.main.engine
  engine_version     = aws_rds_cluster.main.engine_version

  # Parameter group
  db_parameter_group_name = aws_db_parameter_group.aurora.name

  # Performance Insights
  performance_insights_enabled          = var.performance_insights_enabled
  performance_insights_retention_period = var.performance_insights_enabled ? var.performance_insights_retention_period : null
  performance_insights_kms_key_id       = var.performance_insights_enabled ? local.kms_key_id : null

  # Monitoring
  monitoring_interval = 60
  monitoring_role_arn = aws_iam_role.rds_enhanced_monitoring.arn

  # Maintenance
  preferred_maintenance_window = var.preferred_maintenance_window
  auto_minor_version_upgrade   = true

  # Promotion tier (lower = higher priority for failover)
  promotion_tier = count.index

  # Public accessibility (should always be false for security)
  publicly_accessible = false

  tags = merge(local.common_tags, {
    Name = "${local.name_prefix}-aurora-instance-${count.index}"
    Role = count.index == 0 ? "writer" : "reader"
  })

  lifecycle {
    ignore_changes = [
      engine_version,
    ]
  }
}

# -----------------------------------------------------------------------------
# IAM Role for Enhanced Monitoring
# -----------------------------------------------------------------------------

resource "aws_iam_role" "rds_enhanced_monitoring" {
  name = "${local.name_prefix}-rds-enhanced-monitoring"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "monitoring.rds.amazonaws.com"
        }
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_role_policy_attachment" "rds_enhanced_monitoring" {
  role       = aws_iam_role.rds_enhanced_monitoring.name
  policy_arn = "arn:aws:iam::aws:policy/service-role/AmazonRDSEnhancedMonitoringRole"
}

# -----------------------------------------------------------------------------
# IAM Policy for Database Authentication
# -----------------------------------------------------------------------------

resource "aws_iam_policy" "db_access" {
  name        = "${local.name_prefix}-aurora-db-access"
  description = "Policy for IAM database authentication to Aurora PostgreSQL"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "rds-db:connect"
        ]
        Resource = [
          "arn:aws:rds-db:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:dbuser:${aws_rds_cluster.main.cluster_resource_id}/*"
        ]
      }
    ]
  })

  tags = local.common_tags
}

# Policy for reading the master password from Secrets Manager
resource "aws_iam_policy" "db_secret_access" {
  name        = "${local.name_prefix}-aurora-secret-access"
  description = "Policy for reading Aurora PostgreSQL master password from Secrets Manager"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "secretsmanager:GetSecretValue",
          "secretsmanager:DescribeSecret"
        ]
        Resource = [
          aws_secretsmanager_secret.db_master_password.arn
        ]
      },
      {
        Effect = "Allow"
        Action = [
          "kms:Decrypt"
        ]
        Resource = local.kms_key_id != null ? [local.kms_key_id] : ["*"]
        Condition = {
          StringEquals = {
            "kms:ViaService" = "secretsmanager.${data.aws_region.current.name}.amazonaws.com"
          }
        }
      }
    ]
  })

  tags = local.common_tags
}

# -----------------------------------------------------------------------------
# CloudWatch Alarms for Database Monitoring
# -----------------------------------------------------------------------------

resource "aws_cloudwatch_metric_alarm" "cpu_utilization" {
  alarm_name          = "${local.name_prefix}-aurora-cpu-utilization"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "CPUUtilization"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = 80
  alarm_description   = "Aurora cluster CPU utilization is above 80%"
  treat_missing_data  = "notBreaching"

  dimensions = {
    DBClusterIdentifier = aws_rds_cluster.main.cluster_identifier
  }

  tags = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "freeable_memory" {
  alarm_name          = "${local.name_prefix}-aurora-freeable-memory"
  comparison_operator = "LessThanThreshold"
  evaluation_periods  = 3
  metric_name         = "FreeableMemory"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = 256000000 # 256 MB in bytes
  alarm_description   = "Aurora cluster freeable memory is below 256 MB"
  treat_missing_data  = "notBreaching"

  dimensions = {
    DBClusterIdentifier = aws_rds_cluster.main.cluster_identifier
  }

  tags = local.common_tags
}

resource "aws_cloudwatch_metric_alarm" "database_connections" {
  alarm_name          = "${local.name_prefix}-aurora-database-connections"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = 3
  metric_name         = "DatabaseConnections"
  namespace           = "AWS/RDS"
  period              = 300
  statistic           = "Average"
  threshold           = 100
  alarm_description   = "Aurora cluster database connections exceed 100"
  treat_missing_data  = "notBreaching"

  dimensions = {
    DBClusterIdentifier = aws_rds_cluster.main.cluster_identifier
  }

  tags = local.common_tags
}
