terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.75, != 5.86.0"
    }
    grafana = {
      source  = "grafana/grafana"
      version = "~> 5.3"
    }
  }
  required_version = "~> 1.0"
}
