# Commented out at cutover: these records (ccms-ebs-fin-upg, ccms-ebs-db-fin-upg, ccms-ebs-app1/2-fin-upg) are taken
# over by ccms-feasibility/ccms-ebs-fin/dns.tf, which points them at the migrated servers. Applying this removes
# them here first, so the feasibility apply can create them.

# resource "aws_route53_record" "ebsapps" {
#   provider = aws.core-vpc
#   zone_id  = data.aws_route53_zone.external.zone_id
#   name     = "${local.component_name}-${local.env_label}"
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
#   name     = "${local.ebs_base}-db-${local.ebs_variant}-${local.env_label}"
#   type     = "A"
#   ttl      = 300
#   records  = [module.oracle_ebs_db.private_ip]
# }
#
# resource "aws_route53_record" "ebsapps_instance" {
#   count    = 2
#   provider = aws.core-vpc
#   zone_id  = data.aws_route53_zone.external.zone_id
#   name     = "${local.ebs_base}-app${count.index + 1}-${local.ebs_variant}-${local.env_label}"
#   type     = "A"
#   ttl      = 300
#   records  = [module.oracle_ebs_apps[count.index].private_ip]
# }
