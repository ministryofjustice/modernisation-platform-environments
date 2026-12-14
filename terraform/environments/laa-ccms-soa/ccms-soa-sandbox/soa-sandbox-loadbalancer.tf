#--NEED TO CONFIGURE ACCESS LOGS!!! - AW

#--Admin
resource "aws_lb" "admin" {
  name                       = "${local.component_name}-admin-lb"
  load_balancer_type         = "network"
  internal                   = true
  subnets                    = data.aws_subnets.shared-private.ids
  security_groups            = [aws_security_group.alb_admin.id]
  enable_deletion_protection = true

  access_logs {
    bucket  = module.s3-bucket-logging.bucket.id
    prefix  = local.lb_log_prefix_soa_admin
    enabled = true
  }

  tags = merge(local.tags,
    { Name = lower(format("lb-%s-admin", local.component_name)) }
  )

  depends_on = [module.s3-bucket-logging]
}

resource "aws_lb_target_group" "admin_https" {
  name                 = "ccms-soa-sandbox-admin-https-tg"
  port                 = 443
  protocol             = "TLS"
  vpc_id               = data.aws_vpc.shared.id
  target_type          = "ip"
  deregistration_delay = 30

  health_check {
    enabled             = true
    interval            = 30
    path                = "/weblogic/ready"
    port                = local.application_data.accounts[local.environment].admin_ssl_port
    protocol            = "HTTPS"
    timeout             = 5
    healthy_threshold   = 3
    unhealthy_threshold = 3
    matcher             = "200"
  }
}

resource "aws_lb_listener" "admin443" {
  load_balancer_arn = aws_lb.admin.id
  port              = 443
  protocol          = "TLS"
  ssl_policy        = "ELBSecurityPolicy-TLS-1-2-2017-01"
  certificate_arn   = aws_acm_certificate_validation.soa-sandbox.certificate_arn
  default_action {
    target_group_arn = aws_lb_target_group.admin_https.id
    type             = "forward"
  }
}

resource "aws_lb_listener" "admin_ssl_port" {
  load_balancer_arn = aws_lb.admin.id
  port              = local.application_data.accounts[local.environment].admin_ssl_port
  protocol          = "TLS"
  ssl_policy        = "ELBSecurityPolicy-TLS-1-2-2017-01"
  certificate_arn   = aws_acm_certificate_validation.soa-sandbox.certificate_arn
  default_action {
    target_group_arn = aws_lb_target_group.admin_https.id
    type             = "forward"
  }
}

#--Managed
resource "aws_lb" "managed" {
  name                       = "${local.component_name}-managed-api-lb"
  load_balancer_type         = "network"
  internal                   = true
  subnets                    = data.aws_subnets.shared-private.ids
  security_groups            = [aws_security_group.alb_managed.id]
  enable_deletion_protection = true

  access_logs {
    bucket  = module.s3-bucket-logging.bucket.id
    prefix  = local.lb_log_prefix_soa_managed
    enabled = true
  }

  tags = merge(local.tags,
    { Name = lower(format("lb-%s-managed", local.component_name)) }
  )

  depends_on = [module.s3-bucket-logging]
}

resource "aws_lb_target_group" "managed_https" {
  name                 = "ccms-soa-sandbox-mgd-https-tg"
  port                 = 443
  protocol             = "TLS"
  vpc_id               = data.aws_vpc.shared.id
  target_type          = "ip"
  deregistration_delay = 30

  health_check {
    enabled             = true
    interval            = 30
    path                = "/weblogic/ready"
    port                = local.application_data.accounts[local.environment].admin_ssl_port
    protocol            = "HTTPS"
    timeout             = 5
    healthy_threshold   = 3
    unhealthy_threshold = 3
    matcher             = "200"
  }
}

resource "aws_lb_listener" "managed443" {
  load_balancer_arn = aws_lb.managed.id
  port              = 443
  protocol          = "TLS"
  ssl_policy        = "ELBSecurityPolicy-TLS-1-2-2017-01"
  certificate_arn   = aws_acm_certificate_validation.soa-sandbox.certificate_arn
  default_action {
    target_group_arn = aws_lb_target_group.managed_https.id
    type             = "forward"
  }
}

resource "aws_lb_listener" "managed_ssl_port" {
  load_balancer_arn = aws_lb.managed.id
  port              = local.application_data.accounts[local.environment].managed_ssl_port
  protocol          = "TLS"
  ssl_policy        = "ELBSecurityPolicy-TLS-1-2-2017-01"
  certificate_arn   = aws_acm_certificate_validation.soa-sandbox.certificate_arn
  default_action {
    target_group_arn = aws_lb_target_group.managed_https.id
    type             = "forward"
  }
}

resource "aws_lb" "http_redirect_managed_alb" {
  count                      = local.alb_80_enabled ? 1 : 0
  name                       = "${local.application_data.accounts[local.environment].app_name}-api-http-lb"
  internal                   = true
  load_balancer_type         = "application"
  subnets                    = data.aws_subnets.shared-private.ids
  security_groups            = [aws_security_group.alb_http_managed[count.index].id]
  enable_deletion_protection = false

  access_logs {
    bucket  = module.s3-bucket-logging.bucket.id
    prefix  = local.lb_log_prefix_soa_managed_redirect
    enabled = true
  }

  tags = merge(local.tags,
    { Name = lower(format("lb-%s-managed-http-redirect", local.application_data.accounts[local.environment].app_name)) }
  )

  depends_on = [module.s3-bucket-logging]
}

resource "aws_lb_listener" "alb_managed_http_listener" {
  count             = local.alb_80_enabled ? 1 : 0
  load_balancer_arn = aws_lb.http_redirect_managed_alb[count.index].arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.managed_alb_https.arn

    # redirect {
    #   protocol    = "HTTPS"
    #   port        = "443"
    #   host        = "${local.application_data.accounts[local.environment].managed_hostname}.${trimsuffix(data.aws_route53_zone.external.name, ".")}"
    #   path        = "/#{path}"
    #   query       = "#{query}"
    #   status_code = "HTTP_301"
    # }
  }
}

resource "aws_lb_target_group" "managed_alb_http" {
  count                = local.alb_80_enabled ? 1 : 0
  name                 = "${local.application_data.accounts[local.environment].app_name}-http-alb-tg"
  port                 = 80
  protocol             = "TCP"
  vpc_id               = data.aws_vpc.shared.id
  target_type          = "alb"
  deregistration_delay = 30

  health_check {
    protocol            = "HTTP"
    path                = "/weblogic/ready"
    port                = 80
    matcher             = "200,301"
    interval            = 5
    timeout             = 2
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

resource "aws_lb_target_group_attachment" "nlb_to_alb_target_group_attachment" {
  count            = local.alb_80_enabled ? 1 : 0
  target_group_arn = aws_lb_target_group.managed_alb_http[count.index].arn
  target_id        = aws_lb.http_redirect_managed_alb[count.index].arn
  port             = 80

  depends_on = [aws_lb_target_group.managed_alb_http]
}

resource "aws_lb_listener" "managed80" {
  count             = local.alb_80_enabled ? 1 : 0
  load_balancer_arn = aws_lb.managed.id
  port              = 80
  protocol          = "TCP"


  default_action {
    target_group_arn = aws_lb_target_group.managed_alb_http[count.index].arn
    type             = "forward"
  }
  # lifecycle {
  #   create_before_destroy = true
  # }
}

resource "aws_lb_target_group" "managed_alb_https" {
  name                 = "ccms-soa-sandbox-alb-https-tg"
  port                 = 7002
  protocol             = "HTTPS"
  vpc_id               = data.aws_vpc.shared.id
  target_type          = "ip"
  deregistration_delay = 30

  health_check {
    enabled             = true
    interval            = 5
    path                = "/weblogic/ready"
    port                = local.application_data.accounts[local.environment].managed_ssl_port
    protocol            = "HTTPS"
    timeout             = 2
    healthy_threshold   = 2
    unhealthy_threshold = 2
    matcher             = "200"
  }
}