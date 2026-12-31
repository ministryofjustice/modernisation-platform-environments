terraform {
  required_providers {
    aws = {
      version = "~> 6.75, != 5.86.0"
      source  = "hashicorp/aws"
    }
    grafana = {
      source  = "grafana/grafana"
      version = "~> 4.57.0"
    }
    github = {
      version = "~> 6.0"
      source  = "integrations/github"
    }
    http = {
      version = "~> 3.0"
      source  = "hashicorp/http"
    }
    # Both stacks need this provider until Terraform removes the old PDC Chatbot name suffix.
    random = {
      version = "~> 3.0"
      source  = "hashicorp/random"
    }
  }
  required_version = "~> 1.11"
}
