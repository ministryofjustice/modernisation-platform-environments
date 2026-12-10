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
    archive = {
      version = "2.8.1"
      source  = "hashicorp/archive"
    }
    template = {
      version = "2.2.0"
      source  = "hashicorp/template"
    }

  }
  required_version = "~> 1.10"
}
