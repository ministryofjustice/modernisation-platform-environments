#### This file can be used to store data specific to the member account ####

# Elastic Load Balancing account for eu-west-2, allowed to write access logs to the general logs bucket
data "aws_elb_service_account" "main" {}

# ACM certificate for PPUD TEST ALB
data "aws_acm_certificate" "PPUD_internaltest_cert" {
  count       = local.is-development == true ? 1 : 0
  domain      = "internaltest.ppud.justice.gov.uk"
  most_recent = true
  statuses    = ["ISSUED"]
}

# ACM certificate for WAM TEST ALB
data "aws_acm_certificate" "WAM_internaltest_cert" {
  count       = local.is-development == true ? 1 : 0
  domain      = "waminternaltest.ppud.justice.gov.uk"
  most_recent = true
  statuses    = ["ISSUED"]
}

# ACM certificate for PPUD UAT ALB
data "aws_acm_certificate" "PPUD_UAT_ALB" {
  count       = local.is-preproduction == true ? 1 : 0
  domain      = "uat.ppud.justice.gov.uk"
  most_recent = true
  statuses    = ["ISSUED"]
}

# ACM certificate for WAM UAT ALB
data "aws_acm_certificate" "WAM_UAT_ALB" {
  count       = local.is-preproduction == true ? 1 : 0
  domain      = "wamuat.ppud.justice.gov.uk"
  most_recent = true
  statuses    = ["ISSUED"]
}

# ACM certificate for PPUD Training ALB
data "aws_acm_certificate" "PPUD_Training_ALB" {
  count       = local.is-preproduction == true ? 1 : 0
  domain      = "training.ppud.justice.gov.uk"
  most_recent = true
  statuses    = ["ISSUED"]
}

# ACM certificate for PPUD PROD ALB
data "aws_acm_certificate" "PPUD_PROD_ALB" {
  count       = local.is-production == true ? 1 : 0
  domain      = "ppud.justice.gov.uk"
  most_recent = true
  statuses    = ["ISSUED"]
}

# ACM certificate for WAM PROD ALB
data "aws_acm_certificate" "WAM_PROD_ALB" {
  count       = local.is-production == true ? 1 : 0
  domain      = "wam.ppud.justice.gov.uk"
  most_recent = true
  statuses    = ["ISSUED"]
}

# Preproduction only: egress security group for s618358rgvw201 (S3, AD DNS and SSM), created outside Terraform
data "aws_security_group" "wam_portal_s3_dns_ssm_egress" {
  count = local.is-preproduction == true ? 1 : 0
  name  = "wam-portal-s3-dns-ssm-egress"
}
