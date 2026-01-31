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

# Module instantiations will be added in subsequent tasks
# module "database" {
#   source = "./modules/database"
#   ...
# }

# module "queue" {
#   source = "./modules/queue"
#   ...
# }

# module "compute" {
#   source = "./modules/compute"
#   ...
# }
