mock_provider "aws" {
  mock_resource "aws_wafv2_ip_set" {
    override_during = plan
    defaults = {
      arn = "arn:aws:wafv2:eu-west-2:123456789012:regional/ipset/prtg/00000000-0000-0000-0000-000000000001"
    }
  }
}

mock_provider "aws" {
  alias = "original-session"
  mock_data "aws_caller_identity" {
    defaults = { arn = "arn:aws:iam::123456789012:role/prtg-test" }
  }
}

mock_provider "aws" {
  alias = "modernisation-platform"
  mock_data "aws_secretsmanager_secret_version" {
    defaults = { secret_string = "{\"account_ids\":{}}" }
  }
}

mock_provider "http" {
  mock_data "http" {
    defaults = { response_body = "{\"tags\":{}}" }
  }
}

run "maintenance_precedes_the_allowlist" {
  command = plan
  plan_options {
    target = [aws_wafv2_web_acl.prtg_web_acl]
  }
  variables {
    maintenance_mode         = true
    maintenance_mode_message = "Planned work at A&B <desk> \"one\" 'two'"
  }

  assert {
    condition = one([
      for r in aws_wafv2_web_acl.prtg_web_acl.rule :
      r.action[0].block[0].custom_response[0].response_code == 503 &&
      r.action[0].block[0].custom_response[0].custom_response_body_key == one(aws_wafv2_web_acl.prtg_web_acl.custom_response_body).key &&
      r.statement[0].size_constraint_statement[0].comparison_operator == "GE" &&
      r.statement[0].size_constraint_statement[0].size == 0 &&
      length(r.statement[0].size_constraint_statement[0].field_to_match[0].uri_path) == 1
      if r.priority == 0
    ])
    error_message = "The first rule must match every path and block with HTTP 503 using the maintenance body."
  }

  assert {
    condition = (
      one(aws_wafv2_web_acl.prtg_web_acl.custom_response_body).content_type == "TEXT_HTML" &&
      strcontains(one(aws_wafv2_web_acl.prtg_web_acl.custom_response_body).content, "Planned work at A&amp;B &lt;desk&gt; &quot;one&quot; &#39;two&#39;")
    )
    error_message = "The HTML page must display the configured message as text, not markup."
  }
}

run "disabled_restores_normal_access" {
  command = plan
  plan_options {
    target = [aws_wafv2_web_acl.prtg_web_acl]
  }
  variables {
    maintenance_mode = false
  }

  assert {
    condition = (
      length(aws_wafv2_web_acl.prtg_web_acl.custom_response_body) == 0 &&
      alltrue([for r in aws_wafv2_web_acl.prtg_web_acl.rule : r.priority >= 1]) &&
      one([for r in aws_wafv2_web_acl.prtg_web_acl.rule : length(r.action[0].allow) == 1 if r.priority == 1])
    )
    error_message = "Without maintenance there must be no custom body or override ahead of the PRTG allowlist."
  }
}
