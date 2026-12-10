locals {
  ai_gateway_application_log_group_name = "/aws/eks/${data.aws_eks_cluster.cluster.name}/application/${module.ai_gateway_namespace.name}"
  ai_gateway_aurora_log_group_name      = "/aws/rds/cluster/${module.ai_gateway_aurora.cluster_id}/postgresql"

  # Filter LiteLLM's structured fields to avoid matching Kubernetes metadata.
  ai_gateway_application_query_definitions = {
    "Application/Errors" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        filter data.level in ["ERROR", "CRITICAL"]
        | fields @timestamp, kubernetes.container_name, data.level, data.logger, data.message
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Error Volume by Logger" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        filter data.level in ["ERROR", "CRITICAL"]
        | stats count(*) as errors by kubernetes.container_name, data.logger
        | sort errors desc
        | limit 100
      EOT
    }

    "Application/Proxy Exceptions by Status Code" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        filter data.message like "Exception occured -"
        | parse data.message /Exception occured - (?:litellm_call_id=\S+ - )?(?<status_code>\d{3}):/
        | parse data.message /(?<error_type>litellm\.[A-Za-z]+(Error|Exception))\b/
        | stats count(*) as exceptions by status_code, error_type, data.logger
        | sort exceptions desc
        | limit 100
      EOT
    }

    "Application/LLM API Failures" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        filter data.message like "_handle_llm_api_exception"
          and data.message not like "Violated guardrail policy"
        | parse data.message /litellm_call_id=(?<call_id>\S+)/
        | parse data.message /litellm_call_id=\S+ - (?<status_code>\d{3}):/
        | parse data.message /(?<error_type>litellm\.[A-Za-z]+(Error|Exception))\b/
        | display @timestamp, status_code, error_type, call_id, data.logger, data.message
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Guardrail Blocks" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        filter data.message like "Violated guardrail policy"
        | parse data.message /litellm_call_id=(?<call_id>\S+)/
        | parse data.message /'guardrail_name': '(?<guardrail_name>[^']+)'/
        | parse data.message /'guardrail_mode': '(?<guardrail_mode>[^']+)'/
        | parse data.message /'assessments': \[\{'policy': '(?<policy>[^']+)'/
        | parse data.message /'type': '(?<match_type>[^']+)'/
        | display @timestamp, call_id, guardrail_name, guardrail_mode, policy, match_type
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Guardrail Failures" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        filter data.level in ["WARNING", "ERROR", "CRITICAL"]
          and data.message like /(?i)guardrail/
          and data.message not like "Violated guardrail policy"
        | fields @timestamp, kubernetes.container_name, data.level, data.logger, data.message
        | sort @timestamp desc
        | limit 200
      EOT
    }

    # LiteLLM does not log every rejected request, including some invalid API keys.
    "Application/Authentication and Authorisation Failures" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        filter data.level in ["WARNING", "ERROR", "CRITICAL"]
          and (data.message like /Exception occured - (litellm_call_id=\S+ - )?(401|403):/
            or data.message like /(?i)(authentication error|invalid api key|unauthori[sz]ed)/)
        | fields @timestamp, kubernetes.container_name, data.level, data.logger, data.message
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Rate Limiting and Quota Errors" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        filter data.level in ["WARNING", "ERROR", "CRITICAL"]
          and (data.message like /Exception occured - (litellm_call_id=\S+ - )?429:/
            or data.message like /(?i)(rate.?limit|too many requests|throttlingexception|quota)/)
        | fields @timestamp, kubernetes.container_name, data.level, data.logger, data.message
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Batch Inference Failures" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        filter data.level in ["WARNING", "ERROR", "CRITICAL"]
          and data.message like /(?i)(\/batches|batch (job|inference|request|api)|batch_id|(create|retrieve|cancel)_batch|model-invocation-job)/
        | fields @timestamp, kubernetes.container_name, data.level, data.logger, data.message
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/Dependency Connectivity Failures" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        filter data.level in ["WARNING", "ERROR", "CRITICAL"]
          and (data.logger like "db_spend_update_writer"
            or data.message like /(?i)(postgres|prisma db|reconnect failed|redis|valkey|name resolution|connection (refused|reset|error|timed out)|connect timeout|ssl|tls|certificate|pool timeout)/)
        | fields @timestamp, kubernetes.container_name, data.level, data.logger, data.message
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Application/MCP and Tool Execution Failures" = {
      log_group_names = [local.ai_gateway_application_log_group_name]
      query_string    = <<-EOT
        filter data.level in ["WARNING", "ERROR", "CRITICAL"]
          and data.message like /(?i)(\bmcp\b|tool (call|invocation|execution))/
        | fields @timestamp, kubernetes.container_name, data.level, data.logger, data.message
        | sort @timestamp desc
        | limit 200
      EOT
    }
  }

  # PostgreSQL logs use the UTC:<client>:<user>@<database>:[pid]:<severity>: prefix.
  ai_gateway_database_query_definitions = {
    "Database/PostgreSQL Errors" = {
      log_group_names = [local.ai_gateway_aurora_log_group_name]
      query_string    = <<-EOT
        filter @message like /:(ERROR|FATAL|PANIC):/
        | parse @message /UTC:(?<client>[^:]*):(?<db_user>[^@]*)@(?<db_name>[^:]*):\[(?<pid>\d+)\]:(?<severity>[A-Z]+):\s+(?<detail>.*)/
        | display @timestamp, severity, db_user, db_name, client, detail
        | sort @timestamp desc
        | limit 200
      EOT
    }

    "Database/PostgreSQL Connection and Authentication Failures" = {
      log_group_names = [local.ai_gateway_aurora_log_group_name]
      query_string    = <<-EOT
        filter @message like /:(ERROR|FATAL):/
          and @message like /(?i)(authentication failed|password|pg_hba\.conf|too many (clients|connections)|remaining connection slots|connection (refused|reset|limit)|terminating connection)/
        | parse @message /UTC:(?<client>[^:]*):(?<db_user>[^@]*)@(?<db_name>[^:]*):\[(?<pid>\d+)\]:(?<severity>[A-Z]+):\s+(?<detail>.*)/
        | stats count(*) as failures by severity, db_user, db_name, detail
        | sort failures desc
        | limit 100
      EOT
    }
  }

  ai_gateway_cache_query_definitions = {
    # Some Valkey client errors are logged at NOTICE.
    "Cache/Valkey Engine Errors" = {
      log_group_names = [module.ai_gateway_elasticache_engine_log_group.cloudwatch_log_group_name]
      query_string    = <<-EOT
        filter LogLevel = "WARNING"
          or Message like /(?i)(error|fail|\boom\b|out of memory|rejected|refused|denied|timeout)/
        | stats count(*) as events by CacheNodeId, Role, LogLevel, Message
        | sort events desc
        | limit 100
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

  # Managed rule details may appear at either index.
  ai_gateway_waf_query_templates = {
    "Request Disposition Over Time" = <<-EOT
      stats count(*) as requests by action, bin(5m) as interval
      | sort interval desc
    EOT

    "Blocked Requests by Rule" = <<-EOT
      filter action = "BLOCK"
      | stats count(*) as blocked_requests by terminatingRuleId, coalesce(ruleGroupList.0.terminatingRule.ruleId, ruleGroupList.1.terminatingRule.ruleId) as managed_rule
      | sort blocked_requests desc
      | limit 100
    EOT

    "Blocked Endpoints" = <<-EOT
      filter action = "BLOCK"
      | stats count(*) as blocked_requests by httpRequest.httpMethod, httpRequest.uri, terminatingRuleId, coalesce(ruleGroupList.0.terminatingRule.ruleId, ruleGroupList.1.terminatingRule.ruleId) as managed_rule
      | sort blocked_requests desc
      | limit 100
    EOT

    # Matches both block mode (terminating) and count mode (non-terminating). In count mode,
    # action is the final request disposition, which is decided by a later rule.
    "Copilot Rule Matches" = <<-EOT
      filter terminatingRuleId = "block-copilot" or @message like /"ruleId":"block-copilot"/
      | fields @timestamp, action, terminatingRuleId, httpRequest.uri
      | sort @timestamp desc
      | limit 200
    EOT

    "Top Blocked Client IPs" = <<-EOT
      filter action = "BLOCK"
      | stats count(*) as blocked_requests by httpRequest.clientIp, httpRequest.country
      | sort blocked_requests desc
      | limit 50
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
