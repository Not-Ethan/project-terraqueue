# TerraQueue Specification

## Tech Stack

- **Infrastructure**: Terraform (>= 1.5)
- **Cloud Provider**: AWS
- **Database**: Aurora PostgreSQL 15
- **Queue**: SQS with DLQ
- **Compute**: ECS Fargate
- **Worker**: Python 3.11

## Features

### 1. Database Module (`modules/database/`)
Aurora PostgreSQL cluster with read replica, IAM auth, encryption at rest, and automated backups.

### 2. Queue Module (`modules/queue/`)
SQS queue with dead-letter queue, visibility timeout configuration, and CloudWatch alarm for queue depth.

### 3. Compute Module (`modules/compute/`)
ECS Fargate service with task definition, IAM roles, and auto-scaling based on queue depth.

### 4. Python Worker (`worker/`)
Expense processor that polls SQS, processes messages with idempotency keys, and persists to Aurora.

### 5. Observability
CloudWatch dashboard for queue depth, processing latency, and DB connections.

## File Structure

```
terraqueue/
├── main.tf                 # Root module, wires everything together
├── variables.tf            # Root input variables
├── outputs.tf              # Root outputs (endpoints, ARNs)
├── terraform.tfvars.example
├── modules/
│   ├── database/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   ├── queue/
│   │   ├── main.tf
│   │   ├── variables.tf
│   │   └── outputs.tf
│   └── compute/
│       ├── main.tf
│       ├── variables.tf
│       └── outputs.tf
├── worker/
│   ├── Dockerfile
│   ├── requirements.txt
│   ├── main.py             # SQS polling + processing loop
│   └── db.py               # Aurora connection + idempotent writes
└── dashboards/
    └── cloudwatch.tf       # Observability dashboard
```

## Dependencies

### Terraform
```hcl
terraform {
  required_version = ">= 1.5"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}
```

### Python Worker
```
boto3>=1.28.0
psycopg2-binary>=2.9.0
```

## How to Run

### 1. Configure AWS credentials
```bash
export AWS_PROFILE=your-profile
# or
export AWS_ACCESS_KEY_ID=...
export AWS_SECRET_ACCESS_KEY=...
```

### 2. Initialize and apply Terraform
```bash
cp terraform.tfvars.example terraform.tfvars
# Edit terraform.tfvars with your values

terraform init
terraform plan
terraform apply
```

### 3. Build and push worker image
```bash
cd worker
docker build -t terraqueue-worker .
# Push to ECR (URL from terraform output)
```

### 4. Test locally (optional)
```bash
cd worker
pip install -r requirements.txt
python main.py  # Requires SQS_QUEUE_URL and DB connection env vars
```

### 5. Destroy
```bash
terraform destroy
```
