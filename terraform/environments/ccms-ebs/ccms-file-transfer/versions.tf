terraform {
  required_providers {
    aws = {
      version = "~> 6.75.0"
      source  = "hashicorp/aws"
    }
    dns = {
      version = "~> 3.6.2"
      source  = "hashicorp/dns"
    }
    external = {
      version = "~>2.4.2"
      source  = "hashicorp/external"
    }
    http = {
      version = "~> 3.6.3"
      source  = "hashicorp/http"
    }
    null = {
      source  = "hashicorp/null"
      version = "~> 3.3.2"
    }
  }
  required_version = "~> 1.17.3"
}
