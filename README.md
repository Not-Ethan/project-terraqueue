# TerraQueue

**Production-ready AWS infrastructure for processing expense data at scale using Terraform, SQS, Aurora PostgreSQL, and ECS Fargate.**

TerraQueue demonstrates enterprise-grade cloud architecture patterns: queue-driven processing with dead-letter handling, serverless database scaling, container orchestration with auto-scaling, and comprehensive observability—all deployed as Infrastructure as Code.

## The Problem

Processing financial data (expenses, transactions, invoices) reliably at scale requires:
- **Guaranteed delivery**: No lost messages, even during failures
- **Exactly-once processing**: Idempotency to prevent duplicate records
- **Elastic scaling**: Handle traffic spikes without over-provisioning
- **Full observability**: Know what's happening at all times

TerraQueue solves this with a decoupled, event-driven architecture that scales from zero to thousands of messages per second.

## Architecture

```
┌─────────────┐     ┌──────────────┐     ┌───────────────┐     ┌─────────────────┐
│   Clients   │────▶│   SQS Queue  │────▶│  ECS Fargate  │────▶│ Aurora Postgres │
│ (API/Events)│     │    + DLQ     │     │   Workers     │     │   Serverless    │
└─────────────┘     └──────────────┘     └───────────────┘     └─────────────────┘
                           │                     │                      │
                           └─────────────────────┴──────────────────────┘
                                                 │
                                    ┌────────────────────────┐
                                    │  CloudWatch Dashboard  │
                                    │   Metrics & Alarms     │
                                    └────────────────────────┘
```

**Flow:**
1. Expense messages arrive in SQS (from API Gateway, Lambda, or other producers)
2. ECS Fargate workers poll the queue using long-polling
3. Workers process messages with idempotency keys (prevents duplicates)
4. Successful records are persisted to Aurora PostgreSQL
5. Failed messages retry 3x before moving to Dead-Letter Queue
6. Auto-scaling adjusts worker count based on queue depth

## Tech Stack

| Component | Technology | Why |
|-----------|------------|-----|
| **Infrastructure** | Terraform >= 1.5 | Declarative IaC with state management and module composition |
| **Queue** | Amazon SQS + DLQ | Fully managed, serverless, built-in retry/DLQ support |
| **Database** | Aurora PostgreSQL 15 Serverless v2 | Auto-scaling 0.5-128 ACUs, read replicas, IAM auth |
| **Compute** | ECS Fargate | Serverless containers, no EC2 management, built-in scaling |
| **Worker** | Python 3.11 | boto3 for AWS integration, psycopg2 for PostgreSQL |
| **Observability** | CloudWatch | Unified metrics, alarms, and dashboards |

## Features

### Infrastructure (Terraform Modules)

- **Database Module**: Aurora PostgreSQL cluster with:
  - Serverless v2 auto-scaling (0.5 to 128 ACUs)
  - Read replica for horizontal read scaling
  - IAM database authentication
  - KMS encryption at rest
  - Automated backups with configurable retention
  - Performance Insights enabled
  - Security groups with least-privilege access

- **Queue Module**: SQS with:
  - Dead-Letter Queue (DLQ) for failed messages
  - Configurable visibility timeout and message retention
  - KMS encryption
  - CloudWatch alarms for queue depth monitoring
  - IAM policies for send/receive operations

- **Compute Module**: ECS Fargate with:
  - Task definitions with secrets injection
  - IAM roles (task role + execution role)
  - Queue-depth-based auto-scaling
  - Container Insights enabled
  - ECS Exec for debugging
  - Deployment circuit breaker

### Python Worker

- **Long-polling SQS consumer** with graceful shutdown (SIGTERM/SIGINT)
- **Idempotent processing** using database-level UNIQUE constraints
- **Connection pooling** with psycopg2 ThreadedConnectionPool
- **AWS Secrets Manager integration** for secure credential retrieval
- **Comprehensive logging** with configurable levels
- **94 unit tests** with pytest and mocking

### Observability

CloudWatch dashboard with 40+ widgets tracking:
- Queue depth, DLQ depth, oldest message age
- Messages received, deleted, and in-flight
- ECS task count, CPU/memory utilization
- Database connections, CPU, IOPS, latency
- Buffer cache hit ratio, deadlocks, commit throughput

## Project Structure

```
terraqueue/
├── main.tf                      # Root module - wires components together
├── variables.tf                 # 80+ configurable variables with validation
├── outputs.tf                   # Comprehensive outputs for integration
├── terraform.tfvars.example     # Example configuration
├── modules/
│   ├── database/                # Aurora PostgreSQL Serverless v2
│   │   ├── main.tf              # Cluster, instances, security, secrets
│   │   ├── variables.tf         # Database configuration options
│   │   └── outputs.tf           # Endpoints, ARNs, policies
│   ├── queue/                   # SQS with DLQ
│   │   ├── main.tf              # Queues, policies, alarms
│   │   ├── variables.tf         # Queue configuration options
│   │   └── outputs.tf           # URLs, ARNs, policies
│   └── compute/                 # ECS Fargate
│       ├── main.tf              # Cluster, service, task, auto-scaling
│       ├── variables.tf         # Container and scaling options
│       └── outputs.tf           # Cluster info, IAM roles
├── dashboards/
│   └── cloudwatch.tf            # Observability dashboard (40+ widgets)
└── worker/
    ├── main.py                  # SQS polling loop with signal handling
    ├── db.py                    # Aurora connection pool + idempotent writes
    ├── Dockerfile               # Multi-stage build, non-root user
    ├── requirements.txt         # boto3, psycopg2-binary
    └── tests/                   # 94 unit tests
        ├── test_database.py
        ├── test_expense_worker.py
        ├── test_expense_message.py
        └── test_main_entry.py
```

## Setup

### Prerequisites

- AWS account with appropriate permissions
- Terraform >= 1.5
- Docker (for building worker image)
- Python 3.11+ (for local development)

### 1. Configure AWS Credentials

```bash
export AWS_PROFILE=your-profile
# or
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
export AWS_REGION=us-east-1
```

### 2. Configure Terraform Variables

```bash
cd terraqueue
cp terraform.tfvars.example terraform.tfvars
```

Edit `terraform.tfvars` with your values:
- `vpc_id`: Your VPC ID
- `database_subnet_ids`: At least 2 private subnets
- `compute_subnet_ids`: Private subnets with NAT gateway
- `container_image`: Your ECR repository URL

### 3. Deploy Infrastructure

```bash
terraform init
terraform plan
terraform apply
```

### 4. Build and Push Worker Image

```bash
cd worker

# Build the image
docker build -t terraqueue-worker .

# Tag for ECR (get URL from terraform output)
ECR_URL=$(terraform -chdir=.. output -raw ecs_cluster_name | sed 's/-cluster//')
aws ecr get-login-password | docker login --username AWS --password-stdin $ECR_URL
docker tag terraqueue-worker:latest $ECR_URL/terraqueue-worker:latest
docker push $ECR_URL/terraqueue-worker:latest
```

### 5. Verify Deployment

```bash
# Check ECS service status
aws ecs describe-services \
  --cluster $(terraform output -raw ecs_cluster_name) \
  --services $(terraform output -raw ecs_service_name)

# View CloudWatch dashboard
echo "Dashboard: $(terraform output -raw dashboard_url)"
```

## Usage Examples

### Send a Test Message

```bash
aws sqs send-message \
  --queue-url $(terraform output -raw queue_url) \
  --message-body '{
    "idempotency_key": "exp-001",
    "user_id": "user-123",
    "amount": 49.99,
    "currency": "USD",
    "expense_date": "2024-01-15",
    "category": "meals",
    "description": "Team lunch"
  }'
```

### Check Queue Metrics

```bash
aws sqs get-queue-attributes \
  --queue-url $(terraform output -raw queue_url) \
  --attribute-names ApproximateNumberOfMessages
```

### Debug Worker with ECS Exec

```bash
# Get a running task ID
TASK_ID=$(aws ecs list-tasks \
  --cluster $(terraform output -raw ecs_cluster_name) \
  --service-name $(terraform output -raw ecs_service_name) \
  --query 'taskArns[0]' --output text | cut -d'/' -f3)

# Exec into the container
aws ecs execute-command \
  --cluster $(terraform output -raw ecs_cluster_name) \
  --task $TASK_ID \
  --container worker \
  --interactive \
  --command /bin/sh
```

### Local Development

```bash
cd worker
pip install -r requirements.txt

# Set environment variables
export SQS_QUEUE_URL="https://sqs..."
export DB_HOST="your-aurora-endpoint"
export DB_NAME="terraqueue"
export DB_USERNAME="terraqueue_admin"
export DB_PASSWORD="..."

# Run locally
python main.py
```

### Run Tests

```bash
cd worker
pip install pytest pytest-mock
pytest tests/ -v
```

## Configuration Reference

Key variables (see `terraform.tfvars.example` for complete list):

| Variable | Default | Description |
|----------|---------|-------------|
| `database_instance_class` | `db.serverless` | Use Serverless v2 for auto-scaling |
| `database_serverless_max_capacity` | `4` | Max ACUs (cost control) |
| `queue_visibility_timeout` | `300` | Seconds before retry (match processing time) |
| `queue_max_receive_count` | `3` | Retries before DLQ |
| `ecs_autoscaling_max_capacity` | `10` | Max concurrent workers |
| `ecs_scale_up_threshold` | `10` | Queue depth to trigger scale-up |

## Cleanup

```bash
# Destroy all resources
terraform destroy

# Note: Database deletion protection is enabled by default
# To destroy, first set: database_deletion_protection = false
```

## License

MIT
