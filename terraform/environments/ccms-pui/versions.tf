terraform {
  required_providers {
    aws = {
      version = "6.75.0"
      source  = "hashicorp/aws"
    }
    http = {
      version = "3.0.0"
      source  = "hashicorp/http"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "2.7.1"
    }
    random = {
      source  = "hashicorp/random"
      version = "3.7.2"
    }
    null = {
      source  = "hashicorp/null"
      version = "3.2.4"
    }
  }
  # The pipeline doesn't use this version as it use workflow version
  required_version = "~> 1.0"
}
