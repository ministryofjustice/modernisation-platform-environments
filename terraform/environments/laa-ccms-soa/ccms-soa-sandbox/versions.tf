terraform {
  required_providers {
    aws = {
      version = "= 6.75.0"
      source  = "hashicorp/aws"
    }
    dns = {
      version = "= 3.6.2"
      source  = "hashicorp/dns"
    }
    external = {
      version = "= 2.4.2"
      source  = "hashicorp/external"
    }
    http = {
      version = "= 3.6.3"
      source  = "hashicorp/http"
    }
    template = {
      version = "= 2.2.0"
      source  = "hashicorp/template"
    }
  }
  required_version = "= 1.7.3"
}
