locals {
  target_group_arns = { for k, v in aws_lb_target_group.tribunals_target_group : k => v.arn }

  # Create a mapping between listener headers and target group ARNs
  listener_header_to_target_group = {
    for k, v in var.services : v.name_prefix => (
      aws_lb_target_group.tribunals_target_group[k].arn
    )
  }
  service_priorities = {
    # Priorities 1-3 are reserved for the maintenance page and its synthetic-monitor
    # exemptions (lower priority number = evaluated first = takes precedence)
    adminappeals             = 4
    administrativeappeals    = 5
    carestandards            = 6
    charity                  = 7
    cicap                    = 8
    claimsmanagement         = 9
    consumercreditappeals    = 10
    employmentappeals        = 11
    estateagentappeals       = 12
    financeandtax            = 13
    immigrationservices      = 14
    informationrights        = 15
    landregistrationdivision = 16
    landschamber             = 17
    phl                      = 18
    siac                     = 19
    tax                      = 21
    taxandchancery_ut        = 22
    transportappeals         = 23
    asylumsupport            = 24
  }
}

# tfsec:ignore:aws-elb-alb-not-public
resource "aws_lb" "tribunals_lb" {
  #checkov:skip=CKV_AWS_91:"Access logging not required for this load balancer"
  #checkov:skip=CKV2_AWS_28:"WAF protection is handled at CloudFront level"
  #tfsec:ignore:AVD-AWS-0053
  name                       = "tribunals-lb"
  load_balancer_type         = "application"
  security_groups            = [aws_security_group.tribunals_lb_sc.id]
  subnets                    = data.aws_subnets.shared-public.ids
  enable_deletion_protection = true
  internal                   = false
  drop_invalid_header_fields = true
}

resource "aws_security_group" "tribunals_lb_sc" {
  #checkov:skip=CKV_AWS_260:"Public access required for web application"
  #checkov:skip=CKV_AWS_382:"Full egress access required for dynamic port mapping"
  name        = "tribunals-load-balancer-sg"
  description = "control access to the load balancer"
  vpc_id      = data.aws_vpc.shared.id

  # Block malicious IPs - applied before allow rules
  ingress {
    description = "block malicious IP 159.26.119.67"
    from_port   = 0
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = ["159.26.119.67/32"]
  }

  ingress {
    description = "block malicious IP 18.168.1.44"
    from_port   = 0
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = ["18.168.1.44/32"]
  }

  ingress {
    description = "block malicious IP 52.56.214.195"
    from_port   = 0
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = ["52.56.214.195/32"]
  }

  ingress {
    description = "block malicious IP 13.42.111.82"
    from_port   = 0
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = ["13.42.111.82/32"]
  }

  ingress {
    description = "block malicious IP 35.177.145.184"
    from_port   = 0
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = ["35.177.145.184/32"]
  }

  ingress {
    description = "block malicious IP 13.230.30.133"
    from_port   = 0
    to_port     = 65535
    protocol    = "tcp"
    cidr_blocks = ["13.230.30.133/32"]
  }

  ingress {
    description = "allow all traffic on HTTPS port 443"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  ingress {
    description = "allow all traffic on HTTP port 80"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    description = "allow all outbound traffic from the load balancer - needed due to dynamic port mapping on ec2 instance"
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

resource "aws_lb_target_group" "tribunals_target_group" {
  #checkov:skip=CKV_AWS_261:"Health check is properly configured with path and matcher"
  for_each = var.services
  name     = "${each.value.module_key}-tg"
  #checkov:skip=CKV_AWS_378: Allow HTTP protocol for transport
  port                 = each.value.port
  protocol             = "HTTP"
  vpc_id               = data.aws_vpc.shared.id
  target_type          = "instance"
  deregistration_delay = 30

  stickiness {
    type = "lb_cookie"
  }

  health_check {
    healthy_threshold = "3"
    interval          = "15"
    #checkov:skip=CKV_AWS_378: Allow HTTP protocol for transport
    protocol            = "HTTP"
    unhealthy_threshold = "3"
    matcher             = "200-499"
    timeout             = "10"
    path                = "/"
  }
}

data "aws_instances" "primary_instance" {
  filter {
    name   = "tag:Role"
    values = ["Primary"]
  }

  depends_on = [aws_autoscaling_group.tribunals-all-asg]
}

data "aws_instances" "backup_instance" {
  filter {
    name   = "tag:Role"
    values = ["Backup"]
  }

  depends_on = [aws_autoscaling_group.tribunals-all-asg]
}

# Make sure that the ec2 instance tagged as 'tribunals-instance' exists
# before adding aws_lb_target_group_attachment, otherwise terraform will fail
resource "aws_lb_target_group_attachment" "tribunals_target_group_attachment" {
  # Skip attachment entirely if there is currently no running primary instance
  # (e.g. mid-replacement), rather than failing the whole plan/apply.
  # Gated on desired_capacity (always known at plan time) rather than
  # data.aws_instances.primary_instance.ids directly: that data source
  # depends_on the ASG, so any in-place ASG update defers it to apply-time,
  # making length() on it unresolvable for for_each's key set (RST-cve-2026-105519).
  for_each         = aws_autoscaling_group.tribunals-all-asg.desired_capacity > 0 ? aws_lb_target_group.tribunals_target_group : {}
  target_group_arn = each.value.arn
  # target_id points to primary ec2 instance, change "primary_instance" to "backup_instance" in order to point at backup ec2 instance
  target_id = data.aws_instances.primary_instance.ids[0]
  port      = each.value.port

  depends_on = [data.aws_instances.primary_instance]
}

resource "aws_lb_listener" "tribunals_lb" {
  depends_on = [
    aws_acm_certificate_validation.external
  ]
  certificate_arn   = aws_acm_certificate.external.arn
  load_balancer_arn = aws_lb.tribunals_lb.arn
  port              = 443
  protocol          = "HTTPS"
  ssl_policy        = "ELBSecurityPolicy-TLS13-1-2-2021-06"

  default_action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/plain"
      message_body = "No matching rule found"
      status_code  = "404"
    }
  }
}

resource "aws_lb_listener_rule" "tribunals_lb_rule" {
  for_each = local.listener_header_to_target_group

  listener_arn = aws_lb_listener.tribunals_lb.arn
  priority     = local.service_priorities[each.key]
  action {
    type             = "forward"
    target_group_arn = each.value
  }

  condition {
    host_header {
      values = ["*${each.key}.*"]
    }
  }
}

# Dynatrace synthetic monitor exemptions - RST-cve-2026-105519: these two
# hosts have active synthetic checks, so they must keep returning 200
# during the maintenance window rather than the 503 below. Priorities
# 1-2 here are lower than both the catch-all (3) and every per-app rule
# (4+), so ALB (lowest-priority-number-first) matches these before either.
resource "aws_lb_listener_rule" "maintenance_page_synthetic_exempt_landregistrationdivision" {
  count        = local.is-production ? 1 : 0
  listener_arn = aws_lb_listener.tribunals_lb.arn
  priority     = 1

  action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/html"
      message_body = "<!DOCTYPE html><html><head><title>OK</title></head><body>OK</body></html>"
      status_code  = "200"
    }
  }

  condition {
    host_header {
      values = ["*landregistrationdivision.*"]
    }
  }
}

resource "aws_lb_listener_rule" "maintenance_page_synthetic_exempt_employmentappeals" {
  count        = local.is-production ? 1 : 0
  listener_arn = aws_lb_listener.tribunals_lb.arn
  priority     = 2

  action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/html"
      message_body = "<!DOCTYPE html><html><head><title>OK</title></head><body>OK</body></html>"
      status_code  = "200"
    }
  }

  condition {
    host_header {
      values = ["*employmentappeals.*"]
    }
  }
}

# Maintenance page - RST-cve-2026-105519: enabled for the production
# catch-up patch window only (dev/preprod already patched, see PR history).
# Comment this back out and re-apply once production is confirmed healthy.
resource "aws_lb_listener_rule" "maintenance_page" {
  count        = local.is-production ? 1 : 0
  listener_arn = aws_lb_listener.tribunals_lb.arn
  priority     = 3

  action {
    type = "fixed-response"
    fixed_response {
      content_type = "text/html"
      message_body = <<EOF
<!DOCTYPE html>
<html lang="en">
<head>
    <meta charset="UTF-8">
    <meta name="viewport" content="width=device-width, initial-scale=1.0">
    <title>Maintenance - We'll be back soon</title>
</head>
<body style="font-family:Arial,sans-serif;text-align:center;padding:40px;max-width:600px;margin:0 auto">
    <div style="background:#fff;padding:20px;border-radius:10px">
        <h1>We'll be back soon!</h1>
        <p>We are currently performing scheduled maintenance to improve our services. We apologize for any inconvenience.</p>
        <p>Please check back shortly. Thank you for your patience.</p>
    </div>
</body>
</html>
EOF
      status_code  = "503"
    }
  }

  condition {
    host_header {
      values = ["*.*"]
    }
  }
}
