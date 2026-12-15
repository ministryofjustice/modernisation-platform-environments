variable "name" {
  description = "Name used for the Coraza validator Kubernetes resources."
  type        = string
  default     = "coraza-validator"
}

variable "namespace" {
  description = "Namespace in which to deploy the Coraza validator."
  type        = string
}

variable "image" {
  description = "Versioned container image containing the Coraza admission webhook."
  type        = string
}

variable "replicas" {
  description = "Number of Coraza validator replicas."
  type        = number
  default     = 2

  validation {
    condition     = var.replicas >= 1 && floor(var.replicas) == var.replicas
    error_message = "Replicas must be a positive whole number."
  }
}

variable "coraza_cp_configmap_name" {
  description = "Existing ConfigMap containing the CP-managed Coraza configuration."
  type        = string
  default     = "coraza-cp-config"
}

variable "webhook_enabled" {
  description = "Whether to register the validating admission webhook."
  type        = bool
  default     = false
}

variable "webhook_failure_policy" {
  description = "Behaviour when Kubernetes cannot contact the admission webhook."
  type        = string
  default     = "Fail"

  validation {
    condition     = contains(["Fail", "Ignore"], var.webhook_failure_policy)
    error_message = "The failure policy must be Fail or Ignore."
  }
}

variable "webhook_timeout_seconds" {
  description = "Maximum time the API server waits for an admission response."
  type        = number
  default     = 5

  validation {
    condition = (
      var.webhook_timeout_seconds >= 1 &&
      var.webhook_timeout_seconds <= 30 &&
      floor(var.webhook_timeout_seconds) == var.webhook_timeout_seconds
    )
    error_message = "The webhook timeout must be a whole number between 1 and 30."
  }
}

variable "namespace_selector" {
  description = "Namespace labels used to scope admission validation. An empty map matches all namespaces."
  type        = map(string)

  default = {
    coraza-validation = "enabled"
  }
}

variable "resources" {
  description = "CPU and memory resources for each validator container."

  type = object({
    requests = map(string)
    limits   = map(string)
  })

  default = {
    requests = {
      cpu    = "100m"
      memory = "128Mi"
    }

    limits = {
      cpu    = "1"
      memory = "512Mi"
    }
  }
}

variable "pod_disruption_budget_enabled" {
  description = "Whether to create a PodDisruptionBudget for the validator."
  type        = bool
  default     = true
}