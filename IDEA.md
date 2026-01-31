# Project: TerraQueue

## Concept

A production-ready Terraform module that provisions a fault-tolerant expense processing pipeline on AWS, demonstrating the exact infrastructure patterns used at financial operations platforms like Ramp. The module deploys Aurora PostgreSQL with read replicas, an SQS-based queue with dead-letter handling, and ECS Fargate workers — all with proper IAM boundaries, encryption at rest, and idempotent processing guarantees. Includes a small Python worker that processes mock "expense transactions" to demonstrate the full data flow from queue ingestion through database persistence with exactly-once semantics.

## Why This Fits the Role

This project directly addresses the core responsibilities listed in the job description:

- **Database infrastructure**: Aurora PostgreSQL with automated failover and read replicas mirrors Ramp's "Amazon Aurora PostgreSQL" stack
- **Real-time queue systems**: SQS with DLQ demonstrates understanding of fault-tolerant message processing (relevant to their Kafka/Celery/SQS requirements)
- **Terraform expertise**: Clean, modular IaC with proper abstractions shows the "Infrastructure-as-Code" proficiency they require
- **Scaling/idempotency**: The worker implements idempotent transaction processing — a critical pattern for financial systems handling payments
- **Container orchestration**: ECS Fargate deployment with proper service discovery aligns with their ECS/EKS requirements

## Key Features

1. **Terraform Module Structure** — Reusable modules for `database/`, `queue/`, and `compute/` with clear input/output contracts and sensible defaults, demonstrating how to "build abstractions within Terraform to simplify architecture"

2. **Aurora PostgreSQL with Failover** — Multi-AZ deployment with a read replica, automated backups, and IAM authentication; includes schema migrations for an `expenses` table with proper indexing

3. **Fault-Tolerant Queue Pipeline** — SQS queue with visibility timeout tuning, dead-letter queue for failed messages, and CloudWatch alarms for queue depth monitoring

4. **Idempotent Python Worker** — ECS Fargate task running a Python service that processes expense events exactly once using database-level idempotency keys, demonstrating understanding of financial system requirements

5. **Observability Stack** — CloudWatch dashboards showing queue depth, processing latency, and database connections; demonstrates production-readiness mindset
