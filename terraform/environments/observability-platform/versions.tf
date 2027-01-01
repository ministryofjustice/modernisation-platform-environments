terraform {
  required_providers {
    aws = {
      version = "~> 6.75, != 5.86.0"
      source  = "hashicorp/aws"
    }
    grafana = {
      source  = "grafana/grafana"
      version = "~> 5.3.0"
    }
    github = {
      version = "~> 6.0"
      source  = "integrations/github"
    }
    http = {
      version = "~> 3.0"
      source  = "hashicorp/http"
    }
  }
  required_version = "~> 1.11"
}
