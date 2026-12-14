########################################
# Application Load Balancer for OPAHUB
########################################

resource "aws_lb" "opahub" {
  count              = local.is-development ? 1 : 0
  name               = "${local.opa_app_name}-lb"
  load_balancer_type = "application"
  internal           = true

  subnets = data.aws_subnets.shared-private[0].ids

  security_groups            = [aws_security_group.opahub_load_balancer[0].id]
  enable_deletion_protection = true
  access_logs {
    bucket  = data.aws_s3_bucket.ccms_oia_logging_bucket[0].id
    prefix  = "${local.opa_app_name}-lb"
    enabled = true
  }
  tags = merge(local.tags,
    { Name = lower(format("%s-lb", local.opa_app_name)) }
  )
  depends_on = [data.aws_s3_bucket.ccms_oia_logging_bucket]
}

########################################
# Target Group
########################################
# resource "aws_lb_target_group" "opahub_target_group" {
#   name                 = "${local.opa_app_name}-tg"
#   port                 = local.application_data.accounts[local.environment].opa_server_port
#   protocol             = "HTTP"
#   vpc_id               = data.aws_vpc.shared.id
#   target_type          = "ip"
#   deregistration_delay = 30

#   stickiness {
#     type = "lb_cookie"
#   }

#   health_check {
#     path                = "/opa/opa-hub/manager"
#     healthy_threshold   = 5
#     interval            = 120
#     protocol            = "HTTP"
#     unhealthy_threshold = 5
#     matcher             = "200"
#     timeout             = 5
#   }

#   tags = merge(local.tags,
#     { Name = lower(format("%s-tg", local.opa_app_name)) }
#   )
# }

resource "aws_lb_target_group" "opahub_ssl_target_group" {
  count                = local.is-development ? 1 : 0
  name                 = "${local.opa_app_name}-ssl-tg"
  port                 = local.application_data.accounts[local.environment].opa_ssl_port
  protocol             = "HTTPS"
  vpc_id               = data.aws_vpc.shared[0].id
  target_type          = "ip"
  deregistration_delay = 30

  stickiness {
    type = "lb_cookie"
  }

  health_check {
    path                = "/weblogic/ready"
    port                = local.application_data.accounts[local.environment].opa_health_check_port
    healthy_threshold   = 5
    interval            = 120
    protocol            = "HTTPS"
    unhealthy_threshold = 5
    matcher             = "200"
    timeout             = 5
  }

  tags = merge(local.tags,
    { Name = lower(format("%s-tg", local.opa_app_name)) }
  )
}
########################################
# Listeners
########################################

resource "aws_lb_listener" "opahub_listener" {
  count             = local.is-development ? 1 : 0
  load_balancer_arn = aws_lb.opahub[0].id
  port              = "443"
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.external[0].arn

  default_action {
    target_group_arn = aws_lb_target_group.opahub_ssl_target_group[0].id
    type             = "forward"
  }
}

# Temp only for DEV OIA
# resource "aws_lb_listener" "opahub_listener_7001" {
#   count             = local.is-development ? 1 : 0
#   load_balancer_arn = aws_lb.opahub.id
#   port              = "7001"
#   protocol          = "HTTP"

#   default_action {
#     target_group_arn = aws_lb_target_group.opahub_target_group.id
#     type             = "forward"
#   }
# }

# Temp only for DEV OIA
# resource "aws_lb_listener" "opahub_listener__preproduction_7001" {
#   count             = local.is-preproduction ? 1 : 0
#   load_balancer_arn = aws_lb.opahub.id
#   port              = "7001"
#   protocol          = "HTTP"

#   default_action {
#     target_group_arn = aws_lb_target_group.opahub_target_group.id
#     type             = "forward"
#   }
# }
