# DNS Configuration

# Creates Route53 DNS records for the opahub LB in Non-Prod
resource "aws_route53_record" "route53_record_opahub_nonprod" {
  count    = local.is-development ? 1 : 0
  provider = aws.core-vpc
  zone_id  = data.aws_route53_zone.external[0].zone_id
  name     = local.opa_app_name
  type     = "A"

  alias {
    name                   = aws_lb.opahub[0].dns_name
    zone_id                = aws_lb.opahub[0].zone_id
    evaluate_target_health = false
  }
}


# Creates Route53 DNS records for the opahub LB in PROD
# resource "aws_route53_record" "route53_record_opahub_prod" {
#   count    = local.is-production ? 1 : 0
#   provider = aws.core-network-services
#   zone_id  = data.aws_route53_zone.laa.zone_id
#   name     = local.opa_app_name
#   type     = "A"
#   alias {
#     name                   = aws_lb.opahub.dns_name
#     zone_id                = aws_lb.opahub.zone_id
#     evaluate_target_health = false
#   }
# }