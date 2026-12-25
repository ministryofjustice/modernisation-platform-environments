terraform {
  required_providers {
    grafana = {
      source  = "grafana/grafana"
      version = "~> 5.3.0"
    }
  }
  required_version = "~> 1.10"
}
