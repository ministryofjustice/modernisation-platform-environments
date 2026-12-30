terraform {
  required_providers {
    aws = {
      version = "6.75.0"
      source  = "hashicorp/aws"
    }
    http = {
      version = "3.6.3"
      source  = "hashicorp/http"
    }
    random = {
      version = "3.9.1"
      source  = "hashicorp/random"
    }
  }
  required_version = "~> 1.0"
}
