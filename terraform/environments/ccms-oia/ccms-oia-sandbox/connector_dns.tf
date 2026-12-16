# DNS Configuration

# Creates Route53 DNS records for the Connector LB in Non-Prod
resource "aws_route53_record" "route53_record_connector_nonprod" {
  count    = local.is-development ? 1 : 0
  provider = aws.core-vpc
  zone_id  = data.aws_route53_zone.external[0].zone_id
  name     = local.connector_app_name
  type     = "A"

  alias {
    name                   = aws_lb.connector[0].dns_name
    zone_id                = aws_lb.connector[0].zone_id
    evaluate_target_health = false
  }
}


# Creates Route53 DNS records for the Connector LB in PROD
# resource "aws_route53_record" "route53_record_connector_prod" {
#   count    = local.is-production ? 1 : 0
#   provider = aws.core-network-services
#   zone_id  = data.aws_route53_zone.laa.zone_id
#   name     = local.connector_app_name
#   type     = "A"
#   alias {
#     name                   = aws_lb.connector.dns_name
#     zone_id                = aws_lb.connector.zone_id
#     evaluate_target_health = false
#   }
# }