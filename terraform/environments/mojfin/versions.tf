terraform {
  required_providers {
    archive = {
      source  = "hashicorp/archive"
      version = "2.8.1"
    }
    aws = {
      version = "6.75.0"
      source  = "hashicorp/aws"
    }
    http = {
      version = "3.6.3"
      source  = "hashicorp/http"
    }
    null = {
      source  = "hashicorp/null"
      version = "3.3.2"
    }
    random = {
      source  = "hashicorp/random"
      version = "3.9.1"
    }
  }
  required_version = "~> 1.0"
}
