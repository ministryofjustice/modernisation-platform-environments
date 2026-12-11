terraform {
  required_providers {
    aws = {
      version = "5.100.0"
      source  = "hashicorp/aws"
    }
    grafana = {
      source  = "grafana/grafana"
      version = "3.25.9"
    }
    github = {
      version = "6.13.0"
      source  = "integrations/github"
    }
    http = {
      version = "3.6.3"
      source  = "hashicorp/http"
    }
  }
  required_version = "~> 1.10"
}
