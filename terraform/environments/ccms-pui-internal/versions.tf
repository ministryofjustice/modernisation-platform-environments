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
    template = {
      version = "2.2.0"
      source  = "hashicorp/template"
    }
  }
  required_version = "~> 1.0"
}
