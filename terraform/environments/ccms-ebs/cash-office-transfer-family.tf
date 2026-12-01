/*
S3 Transfer Family Deployment - Used by cash office to upload files to S3 -- Pre Production/PRODUCTION ONLY!!
This has also been rolled out to QAT Team for test environment and we have end to end automation in place for TEST Environment
so below only applies to preprod and prod.
Due to what appear to be bugs in the aws_s3control_access_grant and awscc_transfer_web_app
resources. Both of these are created an managed manually until those issues can be ironed out.

What should be working configurations have been added to Terraform and left commented
out in:
- modules/transfer-family/grant.tf
- modules/transfer-family/main.tf

Until those bugs are addressed, the below resources are created manually:
- An S3 Transfer Family Web App, using the role ccms-ebs-cashoffice-transfer (created by this module)
  and using the custom domain ccms-file-uploads.laa-production.modernisation-platform.service.justice.gov.uk
- An S3 Access Grant to s3://laa-ccms-inbound-production-mp/* for the AWS Identity Centre Group
  azure-aws-sso-laa-ccms-ebs-s3-cashoffice (which has the group ID c64272c4-30a1-7039-8ffd-af791143da2e).
  This group is bound to the Entra group of the same name.
*/

module "transfer_family" {
  count                         = local.cash_office_enabled ? 1 : 0
  source                        = "./modules/transfer-family"
  aws_account_id                = data.aws_caller_identity.current.account_id
  app_name                      = local.application_name
  bucket_name                   = aws_s3_bucket.buckets["laa-ccms-inbound-${local.environment}-mp"].bucket
  aws_identity_centre_store_arn = (local.environment == "preproduction" || local.environment == "production") ? local.application_data.accounts[local.environment].cash_office_idp_arn : tolist(data.aws_ssoadmin_instances.this[count.index].arns)[0]
}

/*
The resources below here are not a good candidate for inclusion in a module as they require creation
AFTER the manual creation of a webapp/S3 grant and the input of the webapps URL. Once the bugs
above are addressed, they can be included in the above module.
*/

resource "aws_route53_record" "transfer_family" {
  count    = local.cash_office_enabled ? 1 : 0
  provider = aws.core-vpc
  zone_id  = data.aws_route53_zone.external.zone_id
  name     = local.application_data.accounts[local.environment].cash_office_upload_hostname
  type     = "CNAME"
  ttl      = 300
  records  = [aws_cloudfront_distribution.transfer_family[0].domain_name]
}

#--Certs need to be created in us-east-1 as they are associated with Cloudfront
resource "aws_acm_certificate" "transfer_family" {
  count                     = local.cash_office_enabled ? 1 : 0
  provider                  = aws.us-east-1
  domain_name               = trim(data.aws_route53_zone.external.name, ".") #--Remove the trailing dot from the zone name
  subject_alternative_names = ["${local.application_data.accounts[local.environment].cash_office_upload_hostname}.${trim(data.aws_route53_zone.external.name, ".")}"]
  validation_method         = "DNS"
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_acm_certificate_validation" "transfer_family" {
  count                   = local.cash_office_enabled ? 1 : 0
  provider                = aws.us-east-1
  certificate_arn         = aws_acm_certificate.transfer_family[0].arn
  validation_record_fqdns = [for record in aws_route53_record.validation : record.fqdn]
}

#--See member_locals.tf for the validation logic underpinning this resource
resource "aws_route53_record" "validation" {
  provider        = aws.core-vpc
  for_each        = local.cash_office_enabled == true ? local.transfer_family_dvo_map : {}
  allow_overwrite = true
  name            = each.value.name
  records         = [each.value.record]
  ttl             = 60
  type            = each.value.type
  zone_id         = data.aws_route53_zone.external.zone_id
}

#--WAF and ACL resources need to be in us-east-1 as they are associated with Cloudfront
resource "aws_wafv2_ip_set" "transfer_family" {
  count              = local.cash_office_enabled ? 1 : 0
  provider           = aws.us-east-1
  name               = "laa-allow-list"
  description        = "Allowed Internal Ranges for LAA"
  scope              = "CLOUDFRONT"
  ip_address_version = "IPV4"
  addresses = local.environment == "preproduction" || local.environment == "production" ? [
    "51.149.249.0/29",
    "194.33.249.0/29",
    "51.149.249.32/29",
    "194.33.248.0/29",
    "20.49.214.199/32",
    "20.49.214.228/32",
    "20.26.11.71/32",
    "20.26.11.108/32",
    "128.77.75.64/26",
    "18.169.147.172/32",
    "35.176.93.186/32",
    "18.130.148.126/32",
    "35.176.148.126/32",
    "35.176.127.232/32", # London Non-Prod NAT Gateway
    "35.177.145.193/32", # London Non-Prod NAT Gateway
    "18.130.39.94/32",   # London Non-Prod NAT Gateway
    "52.56.212.11/32",   # London Prod NAT Gateway
    "35.176.254.38/32",  # London Prod NAT Gateway
    "35.177.173.197/32"  # London Prod NAT Gateway
    ] : [
    "128.77.75.64/26",
    "35.176.127.232/32", # London Non-Prod NAT Gateway
    "35.177.145.193/32", # London Non-Prod NAT Gateway
    "18.130.39.94/32"    # London Non-Prod NAT Gateway
  ]
}

resource "aws_wafv2_web_acl" "transfer_family" {
  count       = local.cash_office_enabled ? 1 : 0
  provider    = aws.us-east-1
  name        = "cf-ip-restriction-acl"
  description = "LAA Cash Office Allowed"
  scope       = "CLOUDFRONT"
  default_action {
    block {}
  }
  rule {
    name     = "allow-specific-ips"
    priority = 0
    action {
      allow {}
    }
    statement {
      ip_set_reference_statement {
        arn = aws_wafv2_ip_set.transfer_family[0].arn
      }
    }
    visibility_config {
      cloudwatch_metrics_enabled = true
      metric_name                = "AllowSpecificIPs"
      sampled_requests_enabled   = true
    }
  }
  visibility_config {
    cloudwatch_metrics_enabled = true
    metric_name                = "CloudFrontIPACL"
    sampled_requests_enabled   = true
  }
}

resource "aws_cloudfront_distribution" "transfer_family" {
  count           = local.cash_office_enabled ? 1 : 0
  enabled         = true
  comment         = "CloudFront Distribution: cashoffice"
  is_ipv6_enabled = false
  http_version    = "http2" # Automatically supports http/2, http/1.1, and http/1.0
  aliases         = ["${local.application_data.accounts[local.environment].cash_office_upload_hostname}.${trim(data.aws_route53_zone.external.name, ".")}"]
  origin {
    domain_name = local.environment == "test" ? format("%s.transfer-webapp.eu-west-2.on.aws", aws_transfer_web_app.this[count.index].web_app_id) : local.application_data.accounts[local.environment].cash_web_app_url
    origin_id   = "transfer-family"

    custom_origin_config {
      http_port              = 80
      https_port             = 443
      origin_protocol_policy = "https-only"
      origin_ssl_protocols   = ["TLSv1.2"]
    }
    custom_header {
      name  = "X-Transfer-WebApp-Custom-Domain-Template-Version"
      value = "2024-12-01"
    }
  }
  restrictions {
    geo_restriction {
      restriction_type = "none"
    }
  }
  default_cache_behavior {
    cache_policy_id          = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad" # Caching Disabled
    origin_request_policy_id = "b689b0a8-53d0-40ab-baf2-68738e2966ac" # AllViewerExceptHostHeader
    target_origin_id         = "transfer-family"
    viewer_protocol_policy   = "redirect-to-https"
    allowed_methods          = ["GET", "HEAD"]
    cached_methods           = ["GET", "HEAD"]
    compress                 = true
  }
  viewer_certificate {
    cloudfront_default_certificate = false
    acm_certificate_arn            = aws_acm_certificate_validation.transfer_family[0].certificate_arn
    ssl_support_method             = "sni-only"
    minimum_protocol_version       = "TLSv1.2_2025"
  }
  web_acl_id = aws_wafv2_web_acl.transfer_family[0].arn
}

#--WAF logging resources must be in us-east-1 as they are associated with a CLOUDFRONT-scoped WAF ACL
#--AWS requires the log group name to start with "aws-waf-logs-"
resource "aws_cloudwatch_log_group" "transfer_family_waf_logs" {
  count             = local.cash_office_enabled ? 1 : 0
  provider          = aws.us-east-1
  name              = "aws-waf-logs-transfer-family/transfer-family-waf-logs"
  retention_in_days = 30

  tags = merge(local.tags,
    { Name = lower(format("cf-%s-%s-transfer-family-waf-logs", local.application_name, local.environment)) }
  )
}

resource "aws_wafv2_web_acl_logging_configuration" "transfer_family_waf_logging" {
  count    = local.cash_office_enabled ? 1 : 0
  provider = aws.us-east-1

  log_destination_configs = [aws_cloudwatch_log_group.transfer_family_waf_logs[0].arn]
  resource_arn            = aws_wafv2_web_acl.transfer_family[0].arn
}

resource "aws_transfer_web_app" "this" {
  count = local.environment == "test" ? 1 : 0

  identity_provider_details {
    identity_center_config {
      instance_arn = tolist(data.aws_ssoadmin_instances.this[count.index].arns)[0]
      role         = module.transfer_family[count.index].transfer_iam_role_arn
    }
  }
  
  access_endpoint = "https://${local.application_data.accounts[local.environment].cash_office_upload_hostname}.${trim(data.aws_route53_zone.external.name, ".")}"

  tags = merge(local.tags,
    { Name = lower(format("%s-%s-transfer-family-web-app", local.application_name, local.environment)) }
  )
}

data "aws_ssoadmin_instances" "this" {
  count = local.environment == "test" ? 1 : 0
}

data "aws_identitystore_group" "transfer_users" {
  count             = local.environment == "test" ? 1 : 0
  identity_store_id = data.aws_ssoadmin_instances.this[count.index].identity_store_ids[0]

  alternate_identifier {
    unique_attribute {
      attribute_path  = "DisplayName"
      attribute_value = "azure-aws-sso-laa-ccms-ebs-s3-cashoffice-testers"
    }
  }
}

resource "aws_s3control_access_grant" "this" {
  count                     = local.environment == "test" ? 1 : 0
  account_id                = data.aws_caller_identity.current.account_id
  permission                = "READWRITE"
  access_grants_location_id = module.transfer_family[count.index].grant_location
  grantee {
    grantee_type       = "DIRECTORY_GROUP"
    grantee_identifier = data.aws_identitystore_group.transfer_users[count.index].group_id
  }

  access_grants_location_configuration {
    s3_sub_prefix = "*" # Evaluates to s3://test/*
  }
  
  depends_on                = [module.transfer_family[0]]
}

resource "aws_ssoadmin_application_assignment" "webapp_group_assignment" {
  count           = local.environment == "test" ? 1 : 0
  principal_id    = data.aws_identitystore_group.transfer_users[count.index].group_id
  principal_type  = "GROUP"
  application_arn = aws_transfer_web_app.this[count.index].identity_provider_details[0].identity_center_config[0].application_arn

}