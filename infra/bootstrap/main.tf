# Se ejecuta UNA sola vez para crear el bucket del estado remoto.
terraform {
  required_version = ">= 1.10.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.70, < 7.0"
    }
  }
}

variable "bucket" {
  description = "Nombre global único del bucket de estado."
  type        = string
  default     = "logiandes-tfstate-espin"
}

provider "aws" {
  region = "us-east-2"
  default_tags {
    tags = { proyecto = "logiandes", entorno = "compartido", gestionado = "opentofu" }
  }
}

resource "aws_s3_bucket" "estado" {
  bucket = var.bucket
  lifecycle {
    prevent_destroy = true
  }
}

resource "aws_s3_bucket_versioning" "estado" {
  bucket = aws_s3_bucket.estado.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_server_side_encryption_configuration" "estado" {
  bucket = aws_s3_bucket.estado.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm = "AES256"
    }
  }
}

resource "aws_s3_bucket_public_access_block" "estado" {
  bucket                  = aws_s3_bucket.estado.id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

output "bucket" {
  value = aws_s3_bucket.estado.bucket
}
