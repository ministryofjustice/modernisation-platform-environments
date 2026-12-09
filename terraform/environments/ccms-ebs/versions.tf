terraform {
  required_providers {
    archive = {
      source  = "hashicorp/archive"
      version = "~> 2.8.1"
    }
    aws = {
      version = "~> 6.75.0"
      source  = "hashicorp/aws"
    }
    awscc = {
      source  = "hashicorp/awscc"
      version = "~> 1.111.0"
    }
    http = {
      version = "~> 3.6.3"
      source  = "hashicorp/http"
    }
    random = {
      source  = "hashicorp/random"
      version = ">= 3.9.1"
    }
    tls = {
      source  = "hashicorp/tls"
      version = ">= 4.4.2"
    }
    template = {
      version = "~> 2.2.0"
      source  = "hashicorp/template"
    }
  }
  required_version = "~> 1.17.3"
}