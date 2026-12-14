# Shared load balancer access log bucket, managed in ccms-feasibility root
data "aws_s3_bucket" "lb_access_logs" {
  bucket = "${local.application_name}-lb-access-logs"
}

module "alb" {
  # https://github.com/ministryofjustice/laa-ccms-terraform-modules/commit/10d2292
  source = "github.com/ministryofjustice/laa-ccms-terraform-modules//modules/alb?ref=10d2292"

  name               = "${local.component_name}-${local.env_label}"
  subnet_ids         = data.aws_subnets.shared-private.ids
  security_group_ids = [aws_security_group.ebsapps_alb.id]
  vpc_id             = data.aws_vpc.shared.id
  certificate_arn    = data.aws_acm_certificate.wildcard.arn
  target_port        = local.application_data.accounts[local.environment].tg_apps_port

  stickiness = {
    enabled  = true
    duration = 3600
  }

  health_check = {
    path    = "/"
    matcher = "200,400"
  }

  enable_deletion_protection = false

  access_logs = {
    bucket = data.aws_s3_bucket.lb_access_logs.id
    prefix = local.component_name
  }

  alarms = {
    topic_arn         = data.aws_sns_topic.alerts.arn
    min_healthy_hosts = local.ebsapps_count # one target per EBS apps instance
  }

  tags = local.tags
}
