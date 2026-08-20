terraform {
  required_version = ">= 1.5"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

variable "aws_region" {
  description = "AWS region used by the demo."
  type        = string
  default     = "us-east-1"
}

variable "demo_id" {
  description = "Short suffix that makes the demo bucket globally unique."
  type        = string
}

data "aws_caller_identity" "current" {}

resource "aws_s3_bucket" "demo" {
  bucket        = "brainboard-drift-${data.aws_caller_identity.current.account_id}-${var.demo_id}"
  force_destroy = true

  tags = {
    Environment = "managed-by-terraform"
    Owner       = "brainboard-demo"
  }
}

output "bucket_name" {
  value = aws_s3_bucket.demo.bucket
}
