terraform {
  required_providers {
    aws = {
      version = "6.75"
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
  required_version = "1.17.3"
}
