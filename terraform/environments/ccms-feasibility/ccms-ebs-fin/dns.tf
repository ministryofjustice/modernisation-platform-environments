# Same record names as ccms-upg/ccms-ebs-fin/dns.tf; this stack takes them over at switchover.
# Commented out until then: the records still exist in the ccms-upg/ccms-ebs-fin stack

# resource "aws_route53_record" "ebsapps" {
#   provider = aws.core-vpc
#   zone_id  = data.aws_route53_zone.external.zone_id
#   name     = "${local.component_name}-${local.dns_env_label}"
#   type     = "A"
#
#   alias {
#     name                   = module.alb.alb_dns_name
#     zone_id                = module.alb.alb_zone_id
#     evaluate_target_health = false
#   }
# }
#
# resource "aws_route53_record" "ebsdb" {
#   provider = aws.core-vpc
#   zone_id  = data.aws_route53_zone.external.zone_id
#   name     = "${local.ebs_base}-db-${local.ebs_variant}-${local.dns_env_label}"
#   type     = "A"
#   ttl      = 300
#   records  = [module.oracle_ebs_db.private_ip]
# }
#
# resource "aws_route53_record" "ebsapps_instance" {
#   count    = local.ebsapps_count
#   provider = aws.core-vpc
#   zone_id  = data.aws_route53_zone.external.zone_id
#   name     = "${local.ebs_base}-app${count.index + 1}-${local.ebs_variant}-${local.dns_env_label}"
#   type     = "A"
#   ttl      = 300
#   records  = [module.oracle_ebs_apps[count.index].private_ip]
# }
