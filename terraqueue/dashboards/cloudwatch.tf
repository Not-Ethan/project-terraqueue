# TerraQueue - CloudWatch Observability Dashboard
# Provides comprehensive monitoring for queue, compute, and database metrics

# -----------------------------------------------------------------------------
# Variables
# -----------------------------------------------------------------------------

variable "project_name" {
  description = "Project name used for resource naming"
  type        = string
}

variable "environment" {
  description = "Environment name (e.g., dev, staging, prod)"
  type        = string
}

variable "aws_region" {
  description = "AWS region where resources are deployed"
  type        = string
}

# Queue identifiers
variable "queue_name" {
  description = "Name of the main SQS queue"
  type        = string
}

variable "dlq_name" {
  description = "Name of the dead-letter queue"
  type        = string
}

# ECS identifiers
variable "ecs_cluster_name" {
  description = "Name of the ECS cluster"
  type        = string
}

variable "ecs_service_name" {
  description = "Name of the ECS service"
  type        = string
}

# Database identifiers
variable "db_cluster_identifier" {
  description = "Aurora cluster identifier"
  type        = string
}

variable "db_instance_identifier" {
  description = "Aurora writer instance identifier (first instance)"
  type        = string
  default     = ""
}

# Dashboard configuration
variable "dashboard_period" {
  description = "Default period for dashboard widgets in seconds"
  type        = number
  default     = 300
}

variable "tags" {
  description = "Tags to apply to dashboard resources"
  type        = map(string)
  default     = {}
}

# -----------------------------------------------------------------------------
# Locals
# -----------------------------------------------------------------------------

locals {
  dashboard_name = "${var.project_name}-${var.environment}-dashboard"

  # Common widget properties
  widget_width  = 6
  widget_height = 6

  # Use cluster identifier for instance if not specified
  db_instance_id = var.db_instance_identifier != "" ? var.db_instance_identifier : "${var.db_cluster_identifier}-instance-0"
}

# -----------------------------------------------------------------------------
# CloudWatch Dashboard
# -----------------------------------------------------------------------------

resource "aws_cloudwatch_dashboard" "main" {
  dashboard_name = local.dashboard_name

  dashboard_body = jsonencode({
    widgets = concat(
      # Row 1: Dashboard Header
      [
        {
          type   = "text"
          x      = 0
          y      = 0
          width  = 24
          height = 1
          properties = {
            markdown = "# ${var.project_name} - ${var.environment} Environment\n**Region:** ${var.aws_region} | **Dashboard Period:** ${var.dashboard_period}s"
          }
        }
      ],

      # Row 2: Queue Metrics Header
      [
        {
          type   = "text"
          x      = 0
          y      = 1
          width  = 24
          height = 1
          properties = {
            markdown = "## SQS Queue Metrics"
          }
        }
      ],

      # Row 3: Queue Depth and DLQ
      [
        # Queue Depth - Messages Visible
        {
          type   = "metric"
          x      = 0
          y      = 2
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Queue Depth (Messages Visible)"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", var.queue_name, { label = "Messages Visible", color = "#1f77b4" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
            annotations = {
              horizontal = [
                {
                  label = "Warning Threshold"
                  value = 100
                  color = "#ff7f0e"
                }
              ]
            }
          }
        },
        # Messages In Flight
        {
          type   = "metric"
          x      = local.widget_width
          y      = 2
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Messages In Flight"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/SQS", "ApproximateNumberOfMessagesNotVisible", "QueueName", var.queue_name, { label = "In Flight", color = "#2ca02c" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
          }
        },
        # DLQ Message Count
        {
          type   = "metric"
          x      = local.widget_width * 2
          y      = 2
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Dead-Letter Queue Depth"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", var.dlq_name, { label = "DLQ Messages", color = "#d62728" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
            annotations = {
              horizontal = [
                {
                  label = "Alert Threshold"
                  value = 1
                  color = "#d62728"
                }
              ]
            }
          }
        },
        # Oldest Message Age
        {
          type   = "metric"
          x      = local.widget_width * 3
          y      = 2
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Oldest Message Age"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Maximum"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/SQS", "ApproximateAgeOfOldestMessage", "QueueName", var.queue_name, { label = "Age (seconds)", color = "#9467bd" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Seconds"
              }
            }
          }
        }
      ],

      # Row 4: Queue Processing Metrics
      [
        # Messages Received
        {
          type   = "metric"
          x      = 0
          y      = 8
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Messages Received"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Sum"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/SQS", "NumberOfMessagesReceived", "QueueName", var.queue_name, { label = "Received", color = "#1f77b4" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
          }
        },
        # Messages Deleted (Successfully Processed)
        {
          type   = "metric"
          x      = local.widget_width
          y      = 8
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Messages Deleted (Processed)"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Sum"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/SQS", "NumberOfMessagesDeleted", "QueueName", var.queue_name, { label = "Deleted", color = "#2ca02c" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
          }
        },
        # Messages Sent
        {
          type   = "metric"
          x      = local.widget_width * 2
          y      = 8
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Messages Sent"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Sum"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/SQS", "NumberOfMessagesSent", "QueueName", var.queue_name, { label = "Sent", color = "#ff7f0e" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
          }
        },
        # Empty Receives (indicates no messages available)
        {
          type   = "metric"
          x      = local.widget_width * 3
          y      = 8
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Empty Receives"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Sum"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/SQS", "NumberOfEmptyReceives", "QueueName", var.queue_name, { label = "Empty Receives", color = "#7f7f7f" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
          }
        }
      ],

      # Row 5: ECS Metrics Header
      [
        {
          type   = "text"
          x      = 0
          y      = 14
          width  = 24
          height = 1
          properties = {
            markdown = "## ECS Fargate Compute Metrics"
          }
        }
      ],

      # Row 6: ECS Compute Metrics
      [
        # Running Task Count
        {
          type   = "metric"
          x      = 0
          y      = 15
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "ECS Running Tasks"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["ECS/ContainerInsights", "RunningTaskCount", "ClusterName", var.ecs_cluster_name, "ServiceName", var.ecs_service_name, { label = "Running Tasks", color = "#2ca02c" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
          }
        },
        # Desired vs Running Count
        {
          type   = "metric"
          x      = local.widget_width
          y      = 15
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Desired vs Running Tasks"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["ECS/ContainerInsights", "DesiredTaskCount", "ClusterName", var.ecs_cluster_name, "ServiceName", var.ecs_service_name, { label = "Desired", color = "#1f77b4" }],
              ["ECS/ContainerInsights", "RunningTaskCount", "ClusterName", var.ecs_cluster_name, "ServiceName", var.ecs_service_name, { label = "Running", color = "#2ca02c" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
          }
        },
        # CPU Utilization
        {
          type   = "metric"
          x      = local.widget_width * 2
          y      = 15
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "ECS CPU Utilization"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/ECS", "CPUUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.ecs_service_name, { label = "CPU %", color = "#ff7f0e" }]
            ]
            yAxis = {
              left = {
                min   = 0
                max   = 100
                label = "Percent"
              }
            }
            annotations = {
              horizontal = [
                {
                  label = "Warning"
                  value = 80
                  color = "#ff7f0e"
                },
                {
                  label = "Critical"
                  value = 90
                  color = "#d62728"
                }
              ]
            }
          }
        },
        # Memory Utilization
        {
          type   = "metric"
          x      = local.widget_width * 3
          y      = 15
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "ECS Memory Utilization"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/ECS", "MemoryUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.ecs_service_name, { label = "Memory %", color = "#9467bd" }]
            ]
            yAxis = {
              left = {
                min   = 0
                max   = 100
                label = "Percent"
              }
            }
            annotations = {
              horizontal = [
                {
                  label = "Warning"
                  value = 80
                  color = "#ff7f0e"
                },
                {
                  label = "Critical"
                  value = 90
                  color = "#d62728"
                }
              ]
            }
          }
        }
      ],

      # Row 7: Database Metrics Header
      [
        {
          type   = "text"
          x      = 0
          y      = 21
          width  = 24
          height = 1
          properties = {
            markdown = "## Aurora PostgreSQL Database Metrics"
          }
        }
      ],

      # Row 8: Database Primary Metrics
      [
        # Database Connections
        {
          type   = "metric"
          x      = 0
          y      = 22
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Database Connections"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "DatabaseConnections", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Connections", color = "#1f77b4" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
          }
        },
        # CPU Utilization
        {
          type   = "metric"
          x      = local.widget_width
          y      = 22
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Database CPU Utilization"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "CPUUtilization", "DBClusterIdentifier", var.db_cluster_identifier, { label = "CPU %", color = "#ff7f0e" }]
            ]
            yAxis = {
              left = {
                min   = 0
                max   = 100
                label = "Percent"
              }
            }
            annotations = {
              horizontal = [
                {
                  label = "Warning"
                  value = 80
                  color = "#ff7f0e"
                },
                {
                  label = "Critical"
                  value = 90
                  color = "#d62728"
                }
              ]
            }
          }
        },
        # Freeable Memory
        {
          type   = "metric"
          x      = local.widget_width * 2
          y      = 22
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Database Freeable Memory"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "FreeableMemory", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Freeable Memory (bytes)", color = "#2ca02c" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Bytes"
              }
            }
          }
        },
        # Serverless Database Capacity (ACUs)
        {
          type   = "metric"
          x      = local.widget_width * 3
          y      = 22
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Serverless Capacity (ACUs)"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "ServerlessDatabaseCapacity", "DBClusterIdentifier", var.db_cluster_identifier, { label = "ACUs", color = "#9467bd" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "ACUs"
              }
            }
          }
        }
      ],

      # Row 9: Database I/O Metrics
      [
        # Read IOPS
        {
          type   = "metric"
          x      = 0
          y      = 28
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Database Read IOPS"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "ReadIOPS", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Read IOPS", color = "#1f77b4" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count/Second"
              }
            }
          }
        },
        # Write IOPS
        {
          type   = "metric"
          x      = local.widget_width
          y      = 28
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Database Write IOPS"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "WriteIOPS", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Write IOPS", color = "#ff7f0e" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count/Second"
              }
            }
          }
        },
        # Read Latency
        {
          type   = "metric"
          x      = local.widget_width * 2
          y      = 28
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Database Read Latency"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "ReadLatency", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Read Latency (seconds)", color = "#2ca02c" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Seconds"
              }
            }
          }
        },
        # Write Latency
        {
          type   = "metric"
          x      = local.widget_width * 3
          y      = 28
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Database Write Latency"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "WriteLatency", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Write Latency (seconds)", color = "#d62728" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Seconds"
              }
            }
          }
        }
      ],

      # Row 10: Database Additional Metrics
      [
        # Network Throughput
        {
          type   = "metric"
          x      = 0
          y      = 34
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Database Network Throughput"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "NetworkReceiveThroughput", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Receive (bytes/sec)", color = "#1f77b4" }],
              ["AWS/RDS", "NetworkTransmitThroughput", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Transmit (bytes/sec)", color = "#ff7f0e" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Bytes/Second"
              }
            }
          }
        },
        # Buffer Cache Hit Ratio
        {
          type   = "metric"
          x      = local.widget_width
          y      = 34
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Buffer Cache Hit Ratio"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "BufferCacheHitRatio", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Hit Ratio %", color = "#2ca02c" }]
            ]
            yAxis = {
              left = {
                min   = 0
                max   = 100
                label = "Percent"
              }
            }
          }
        },
        # Commit Throughput
        {
          type   = "metric"
          x      = local.widget_width * 2
          y      = 34
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Database Commit Throughput"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "CommitThroughput", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Commits/sec", color = "#9467bd" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count/Second"
              }
            }
          }
        },
        # Deadlocks
        {
          type   = "metric"
          x      = local.widget_width * 3
          y      = 34
          width  = local.widget_width
          height = local.widget_height
          properties = {
            title   = "Database Deadlocks"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Sum"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/RDS", "Deadlocks", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Deadlocks", color = "#d62728" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
            annotations = {
              horizontal = [
                {
                  label = "Alert"
                  value = 1
                  color = "#d62728"
                }
              ]
            }
          }
        }
      ],

      # Row 11: System Overview Header
      [
        {
          type   = "text"
          x      = 0
          y      = 40
          width  = 24
          height = 1
          properties = {
            markdown = "## System Overview - Key Performance Indicators"
          }
        }
      ],

      # Row 12: Overview/Summary Widgets
      [
        # Processing Rate (Messages Received vs Deleted)
        {
          type   = "metric"
          x      = 0
          y      = 41
          width  = 8
          height = local.widget_height
          properties = {
            title   = "Message Processing Rate"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Sum"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/SQS", "NumberOfMessagesReceived", "QueueName", var.queue_name, { label = "Received", color = "#1f77b4" }],
              ["AWS/SQS", "NumberOfMessagesDeleted", "QueueName", var.queue_name, { label = "Processed", color = "#2ca02c" }],
              ["AWS/SQS", "NumberOfMessagesReceived", "QueueName", var.dlq_name, { label = "To DLQ", color = "#d62728" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
          }
        },
        # System Health - Combined CPU
        {
          type   = "metric"
          x      = 8
          y      = 41
          width  = 8
          height = local.widget_height
          properties = {
            title   = "System CPU Utilization"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = false
            metrics = [
              ["AWS/ECS", "CPUUtilization", "ClusterName", var.ecs_cluster_name, "ServiceName", var.ecs_service_name, { label = "ECS CPU %", color = "#1f77b4" }],
              ["AWS/RDS", "CPUUtilization", "DBClusterIdentifier", var.db_cluster_identifier, { label = "Database CPU %", color = "#ff7f0e" }]
            ]
            yAxis = {
              left = {
                min   = 0
                max   = 100
                label = "Percent"
              }
            }
          }
        },
        # Queue Health Status
        {
          type   = "metric"
          x      = 16
          y      = 41
          width  = 8
          height = local.widget_height
          properties = {
            title   = "Queue Backlog Overview"
            region  = var.aws_region
            period  = var.dashboard_period
            stat    = "Average"
            view    = "timeSeries"
            stacked = true
            metrics = [
              ["AWS/SQS", "ApproximateNumberOfMessagesVisible", "QueueName", var.queue_name, { label = "Pending", color = "#1f77b4" }],
              ["AWS/SQS", "ApproximateNumberOfMessagesNotVisible", "QueueName", var.queue_name, { label = "In Flight", color = "#2ca02c" }],
              ["AWS/SQS", "ApproximateNumberOfMessagesDelayed", "QueueName", var.queue_name, { label = "Delayed", color = "#ff7f0e" }]
            ]
            yAxis = {
              left = {
                min   = 0
                label = "Count"
              }
            }
          }
        }
      ]
    )
  })
}

# -----------------------------------------------------------------------------
# Outputs
# -----------------------------------------------------------------------------

output "dashboard_name" {
  description = "The name of the CloudWatch dashboard"
  value       = aws_cloudwatch_dashboard.main.dashboard_name
}

output "dashboard_arn" {
  description = "The ARN of the CloudWatch dashboard"
  value       = aws_cloudwatch_dashboard.main.dashboard_arn
}

output "dashboard_url" {
  description = "URL to access the CloudWatch dashboard in the AWS Console"
  value       = "https://${var.aws_region}.console.aws.amazon.com/cloudwatch/home?region=${var.aws_region}#dashboards:name=${aws_cloudwatch_dashboard.main.dashboard_name}"
}
