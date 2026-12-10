locals {
  ai_gateway_application_log_group_name = "/aws/eks/${data.aws_eks_cluster.cluster.name}/application/${module.ai_gateway_namespace.name}"
  ai_gateway_aurora_log_group_name      = "/aws/rds/cluster/${module.ai_gateway_aurora.cluster_id}/postgresql"

  ai_gateway_application_query_definitions = {
    "Application/Errors" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)(error|exception|traceback|critical|fatal)/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Upstream Provider Failures" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)(upstream|provider|bedrock|anthropic|openai|vertex|gemini).*(error|exception|timeout|throttl|unavailable)/
          or @message like /(?i)(error|exception|timeout|throttl|unavailable).*(upstream|provider|bedrock|anthropic|openai|vertex|gemini)/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Guardrail Events" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)(guardrail|prompt.?attack|violated guardrail policy)/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Guardrail Failures and Throttling" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)guardrail/
          and @message like /(?i)(error|exception|fail|throttl|quota|timeout)/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Authentication and Authorisation Failures" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)(401|403|unauthori[sz]ed|authentication failed|invalid api key|invalid token)/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Rate Limiting and Quota Errors" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)(429|rate.?limit|quota exceeded|too many requests|throttl)/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Batch Inference Failures" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)(batch|model-invocation-job)/
          and @message like /(?i)(error|exception|fail|throttl|timeout|cancel)/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Dependency Connectivity Failures" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)(database|postgres|redis|valkey|dns|name resolution|tls|certificate|connection pool)/
          and @message like /(?i)(error|exception|fail|refused|timeout|unavailable|exhausted)/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/MCP and Tool Execution Failures" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)(mcp|tool invocation|tool execution)/
          and @message like /(?i)(error|exception|fail|timeout|unauthori[sz]ed)/
        | sort @timestamp desc
        | limit 200
      EOT
    }
  }

  ai_gateway_database_query_definitions = {
    "Database/PostgreSQL Errors" = {
      log_group_names = [local.ai_gateway_aurora_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)(ERROR|FATAL|PANIC):/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Database/PostgreSQL Connection and Authentication Failures" = {
      log_group_names = [local.ai_gateway_aurora_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)(connection|authentication|password|no pg_hba.conf entry)/
          and @message like /(?i)(ERROR|FATAL|PANIC|failed|refused|timeout)/
        | sort @timestamp desc
        | limit 200
      EOT
    }
  }

  ai_gateway_cache_query_definitions = {
    "Cache/Valkey Engine Errors" = {
      log_group_names = [module.ai_gateway_elasticache_engine_log_group.cloudwatch_log_group_name]
      query_string    = <<-EOT
        fields @timestamp, @logStream
        | filter @message like /(?i)(error|critical|panic|fail|OOM|out of memory|rejected)/
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Cache/Valkey Slow Log Volume" = {
      log_group_names = [module.ai_gateway_elasticache_slow_log_group.cloudwatch_log_group_name]
      query_string    = <<-EOT
        stats count(*) as slow_log_events by bin(5m) as interval
        | sort interval desc
      EOT
    }
  }

  ai_gateway_waf_query_templates = {
    "Request Disposition Over Time" = <<-EOT
      stats count(*) as requests by action, bin(5m) as interval
      | sort interval desc
    EOT

    "Blocked Requests by Rule" = <<-EOT
      filter action = "BLOCK"
      | stats count(*) as blocked_requests by terminatingRuleType, terminatingRuleId
      | sort blocked_requests desc
      | limit 100
    EOT

    "Blocked Endpoints" = <<-EOT
      filter action = "BLOCK"
      | stats count(*) as blocked_requests by httpRequest.uri, terminatingRuleId
      | sort blocked_requests desc
      | limit 100
    EOT

    "Copilot Rule Matches" = <<-EOT
      filter @message like /(?i)block-copilot/
      # action is the final request disposition; the Copilot rule can be non-terminating.
      | fields @timestamp, action, httpRequest.uri
      | sort @timestamp desc
      | limit 200
    EOT

    "Rate-Based Rule Blocks" = <<-EOT
      filter action = "BLOCK" and terminatingRuleType = "RATE_BASED"
      | stats count(*) as blocked_requests by terminatingRuleId, bin(5m) as interval
      | sort interval desc
      | limit 200
    EOT
  }

  ai_gateway_waf_log_groups = {
    "Public WAF"   = module.waf_ai_gateway_log_group.cloudwatch_log_group_name
    "Internal WAF" = module.waf_ai_gateway_internal_log_group.cloudwatch_log_group_name
  }

  ai_gateway_waf_query_definitions = merge([
    for surface, log_group_name in local.ai_gateway_waf_log_groups : {
      for query_name, query_string in local.ai_gateway_waf_query_templates :
      "WAF/${surface}/${query_name}" => {
        log_group_names = [log_group_name]
        query_string    = query_string
      }
    }
  ]...)

  ai_gateway_cloudwatch_query_definitions = merge(
    local.ai_gateway_application_query_definitions,
    local.ai_gateway_database_query_definitions,
    local.ai_gateway_cache_query_definitions,
    local.ai_gateway_waf_query_definitions,
  )
}

resource "aws_cloudwatch_query_definition" "ai_gateway" {
  for_each = contains(["development", "test"], local.environment) ? local.ai_gateway_cloudwatch_query_definitions : {}

  name            = "AI Gateway/${local.environment}/${each.key}"
  log_group_names = each.value.log_group_names
  query_string    = each.value.query_string
}
