# TerraQueue Implementation Plan

## Task 1: [DONE] Project Setup and Directory Structure
**Depends on:** None
**Description:** Create the project directory structure and initialize Terraform. Set up the root Terraform configuration with required providers and backend configuration placeholder.
**Deliverables:**
- `terraqueue/` directory structure as defined in SPEC
- `main.tf` with terraform block and provider configuration
- `variables.tf` with common root variables (region, environment, project name)
- `outputs.tf` placeholder
- `terraform.tfvars.example` with sample values

## Task 2: [DONE] Database Module
**Depends on:** Task 1
**Description:** Create the Aurora PostgreSQL module with cluster, read replica, security group, subnet group, IAM authentication, encryption at rest, and automated backup configuration.
**Deliverables:**
- `modules/database/main.tf` - Aurora cluster, instances, security group, subnet group, parameter group
- `modules/database/variables.tf` - VPC ID, subnet IDs, instance class, backup retention, etc.
- `modules/database/outputs.tf` - Cluster endpoint, reader endpoint, port, security group ID

## Task 3: [DONE] Queue Module
**Depends on:** Task 1
**Description:** Create the SQS module with main queue, dead-letter queue, redrive policy, visibility timeout configuration, and CloudWatch alarm for queue depth monitoring.
**Deliverables:**
- `modules/queue/main.tf` - SQS queue, DLQ, redrive policy, CloudWatch alarm
- `modules/queue/variables.tf` - Queue name, visibility timeout, message retention, alarm threshold
- `modules/queue/outputs.tf` - Queue URL, Queue ARN, DLQ URL, DLQ ARN

## Task 4: [DONE] Compute Module
**Depends on:** Task 1
**Description:** Create the ECS Fargate module with cluster, task definition, service, IAM roles (task role and execution role), security group, and auto-scaling policies based on SQS queue depth.
**Deliverables:**
- `modules/compute/main.tf` - ECS cluster, task definition, service, IAM roles, security group, auto-scaling
- `modules/compute/variables.tf` - VPC ID, subnet IDs, container image, CPU/memory, queue ARN for scaling
- `modules/compute/outputs.tf` - Cluster ARN, service name, task role ARN

## Task 5: [DONE] Python Worker - Database Layer
**Depends on:** Task 1
**Description:** Create the database connection module with Aurora PostgreSQL connection handling, connection pooling, and idempotent write operations using idempotency keys.
**Deliverables:**
- `worker/db.py` - Connection management, idempotent expense insertion, schema helpers
- `worker/requirements.txt` - boto3, psycopg2-binary dependencies

## Task 6: [DONE] Python Worker - Main Application
**Depends on:** Task 5
**Description:** Create the main worker application with SQS polling loop, message processing, graceful shutdown handling, and integration with the database layer.
**Deliverables:**
- `worker/main.py` - SQS polling, message processing, error handling, graceful shutdown
- `worker/Dockerfile` - Python 3.11 image, dependencies, entrypoint

## Task 7: [DONE] Root Module Integration
**Depends on:** Tasks 2, 3, 4
**Description:** Wire all modules together in the root configuration. Pass outputs between modules (e.g., queue ARN to compute module, database endpoint to compute module via environment variables).
**Deliverables:**
- Updated `main.tf` with module instantiations and inter-module references
- Updated `variables.tf` with all required root variables (VPC, subnets, etc.)
- Updated `outputs.tf` with key outputs (endpoints, ARNs, URLs)
- Updated `terraform.tfvars.example` with all variables

## Task 8: [DONE] Observability Dashboard
**Depends on:** Tasks 2, 3, 4
**Description:** Create CloudWatch dashboard with widgets for queue depth, processing latency, DLQ message count, ECS task count, and database connections.
**Deliverables:**
- `dashboards/cloudwatch.tf` - CloudWatch dashboard resource with JSON definition for all metrics
