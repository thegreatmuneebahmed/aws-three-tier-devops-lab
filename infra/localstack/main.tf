terraform {
  required_version = ">= 1.7, < 2.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}
provider "aws" {
  region                      = "us-east-1"
  access_key                  = "test"
  secret_key                  = "test"
  skip_credentials_validation = true
  skip_requesting_account_id  = true
  skip_metadata_api_check     = true
  s3_use_path_style           = true
  endpoints {
    s3 = "http://127.0.0.1:4566"
  }
}
resource "aws_s3_bucket" "release" {
  bucket = "three-tier-lab-release-manifests"
}
resource "aws_s3_bucket_versioning" "release" {
  bucket = aws_s3_bucket.release.id
  versioning_configuration {
    status = "Enabled"
  }
}
resource "aws_s3_object" "fixture" {
  bucket       = aws_s3_bucket.release.id
  key          = "releases/smoke.json"
  content      = jsonencode({ environment = "local", service = "three-tier-demo" })
  content_type = "application/json"
  depends_on   = [aws_s3_bucket_versioning.release]
}
