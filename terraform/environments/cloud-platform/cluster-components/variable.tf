variable "enable_starter_pack" {
  type        = bool
  default     = true
  description = "Toggle to enable starter pack service"
}

#------------------------------------------------------------------------------
# Optional observability feature flags
#
# These variables default to false. AMP/ADOT can be enabled per BU in
# business-units.json or for a cluster via workflow -var flags, e.g.:
#   "-var=enable_amp_adot=true -var=enable_cloudwatch_observability=true"
#
# BU AMP/ADOT rollout is controlled separately by amp_enabled in
# business-units.json.
#------------------------------------------------------------------------------

variable "enable_amp_adot" {
  type        = bool
  default     = false
  description = "Deploy the AMP workspace and ADOT collector pipeline. BU clusters can also be enabled via amp_enabled in business-units.json."
}

variable "enable_cloudwatch_observability" {
  type        = bool
  default     = false
  description = "Deploy the CloudWatch Observability add-on."
}