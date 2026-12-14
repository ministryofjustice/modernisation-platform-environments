variable "maintenance_mode" {
  type        = bool
  default     = true
  description = "When true, WAF returns a holding page with HTTP 503 for all requests."
}

variable "maintenance_mode_message" {
  type        = string
  default     = "This service is currently unavailable. We are working to restore it as soon as possible. Please try again later."
  description = "Plain-text message displayed on the WAF maintenance page."
}
