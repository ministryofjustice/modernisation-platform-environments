terraform {
  required_providers {
    aws = {
      version = "6.74.0"
      source  = "hashicorp/aws"
    }
    http = {
      version = "3.6.3"
      source  = "hashicorp/http"
    }
    template = {
      version = "2.2.0"
      source  = "hashicorp/template"
    }
    random = {
      source  = "hashicorp/random"
      version = "3.9.1"
    }
    archive = {
      source  = "hashicorp/archive"
      version = "2.7.1"
    }
    null = {
      source  = "hashicorp/null"
      version = "3.3.2"
    }
  }
  required_version = "~> 1.0"
}
