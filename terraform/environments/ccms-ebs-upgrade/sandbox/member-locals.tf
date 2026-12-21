#### This file can be used to store locals specific to the member account ####
locals {
  deploy_sandbox       = contains(["development"], local.environment)
  artefact_bucket_name = "ccms-ebs-${local.component_name}-artefacts"
  logging_bucket_name  = "ccms-ebs-${local.component_name}-logging"
  rsync_bucket_name    = "ccms-ebs-${local.component_name}-dbbackup"
  lb_log_prefix_ebsapp = "${local.component_name}-ebsapps-lb"

  data_subnets = [
    data.aws_subnet.data_subnets_a.id,
    data.aws_subnet.data_subnets_b.id,
    data.aws_subnet.data_subnets_c.id
  ]

  private_subnets = [
    data.aws_subnet.private_subnets_a.id,
    data.aws_subnet.private_subnets_b.id,
    data.aws_subnet.private_subnets_c.id
  ]

  public_subnets = [
    data.aws_subnet.public_subnets_a.id,
    data.aws_subnet.public_subnets_b.id,
    data.aws_subnet.public_subnets_c.id
  ]

  cert_opts    = local.deploy_sandbox ? aws_acm_certificate.external[0].domain_validation_options : []
  cert_arn     = local.deploy_sandbox ? aws_acm_certificate.external[0].arn : null
  cert_zone_id = data.aws_route53_zone.external.zone_id
}
