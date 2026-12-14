########################################
# Application Load Balancer for Adaptor
########################################

resource "aws_lb" "adaptor" {
  count              = local.is-development ? 1 : 0
  name               = "${local.adaptor_app_name}-lb"
  load_balancer_type = "application"
  internal           = true

  subnets = data.aws_subnets.shared-private[0].ids

  security_groups            = [aws_security_group.adaptor_load_balancer[0].id]
  enable_deletion_protection = true
  access_logs {
    bucket  = data.aws_s3_bucket.ccms_oia_logging_bucket[0].id
    prefix  = "${local.adaptor_app_name}-internal-lb"
    enabled = true
  }
  tags = merge(local.tags,
    { Name = lower(format("%s-lb", local.adaptor_app_name)) }
  )
  depends_on = [data.aws_s3_bucket.ccms_oia_logging_bucket]
}

########################################
# Target Group
########################################
resource "aws_lb_target_group" "adaptor_target_group" {
  count                = local.is-development ? 1 : 0
  name                 = "${local.adaptor_app_name}-tg"
  port                 = local.application_data.accounts[local.environment].adaptor_server_port
  protocol             = "HTTP"
  vpc_id               = data.aws_vpc.shared[0].id
  target_type          = "ip"
  deregistration_delay = 30

  health_check {
    path                = "/actuator/health"
    healthy_threshold   = 5
    interval            = 30
    protocol            = "HTTP"
    unhealthy_threshold = 5
    matcher             = "200"
    timeout             = 5
  }

  lifecycle {
    create_before_destroy = true
  }

  tags = merge(local.tags,
    { Name = lower(format("%s-tg", local.adaptor_app_name)) }
  )
}

########################################
# Listeners
########################################

resource "aws_lb_listener" "adaptor_listener" {
  count             = local.is-development ? 1 : 0
  load_balancer_arn = aws_lb.adaptor[0].id
  port              = "443"
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"
  certificate_arn   = aws_acm_certificate.external[0].arn

  default_action {
    target_group_arn = aws_lb_target_group.adaptor_target_group[0].id
    type             = "forward"
  }
}
