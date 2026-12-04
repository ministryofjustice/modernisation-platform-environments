locals {
  # Fluent Bit's kubernetes filter nests each Tetragon event under `data`
  tetragon_query_definitions = {
    "process-executions" = <<-EOT
      fields @timestamp, data.node_name, data.process_exec.process.pod.namespace as namespace, data.process_exec.process.pod.name as pod, data.process_exec.process.binary as binary, data.process_exec.process.arguments as arguments
      | filter ispresent(data.process_exec.process.binary)
      | sort @timestamp desc
      | limit 1000
    EOT

    "execution-from-temporary-paths" = <<-EOT
      fields @timestamp, data.node_name, data.process_exec.process.pod.namespace as namespace, data.process_exec.process.pod.name as pod, data.process_exec.process.binary as binary, data.process_exec.process.arguments as arguments
      | filter data.process_exec.process.binary like /^\/(tmp|var\/tmp|dev\/shm)\//
      | sort @timestamp desc
      | limit 1000
    EOT

    # SUID/SGID and file capability executions, plus fileless or deleted binaries
    "privileged-binary-executions" = <<-EOT
      fields @timestamp, data.node_name, data.process_exec.process.pod.namespace as namespace, data.process_exec.process.pod.name as pod, data.process_exec.process.binary as binary, data.process_exec.process.arguments as arguments, data.process_exec.process.process_credentials.uid as uid, data.process_exec.process.process_credentials.euid as euid
      | filter ispresent(data.process_exec.process.binary_properties.setuid) or ispresent(data.process_exec.process.binary_properties.setgid) or ispresent(data.process_exec.process.binary_properties.privileges_changed.0) or data.process_exec.process.binary_properties.file.inode.links = 0
      | sort @timestamp desc
      | limit 1000
    EOT

    "shell-executions" = <<-EOT
      fields @timestamp, data.node_name, data.process_exec.process.pod.namespace as namespace, data.process_exec.process.pod.name as pod, data.process_exec.process.binary as binary, data.process_exec.process.arguments as arguments
      | filter data.process_exec.process.binary like /\/(bash|dash|sh|zsh|ksh|ash|fish)$/
      | sort @timestamp desc
      | limit 1000
    EOT

    "privilege-escalation" = <<-EOT
      fields @timestamp, data.node_name, data.process_kprobe.process.pod.namespace as namespace, data.process_kprobe.process.pod.name as pod, data.process_kprobe.process.binary as binary, data.process_kprobe.function_name as function, data.process_kprobe.message as message
      | filter data.process_kprobe.policy_name = "privileges-raise"
      | sort @timestamp desc
      | limit 1000
    EOT

    "sensitive-file-access" = <<-EOT
      fields @timestamp, data.node_name, data.process_kprobe.process.pod.namespace as namespace, data.process_kprobe.process.pod.name as pod, data.process_kprobe.process.binary as binary, data.process_kprobe.function_name as function, coalesce(data.process_kprobe.args.0.file_arg.path, data.process_kprobe.args.0.path_arg.path) as path
      | filter data.process_kprobe.policy_name = "sensitive-files"
      | sort @timestamp desc
      | limit 1000
    EOT

    "kernel-module-and-bpf-activity" = <<-EOT
      fields @timestamp, data.node_name, data.process_kprobe.policy_name as policy, data.process_kprobe.process.pod.namespace as namespace, data.process_kprobe.process.pod.name as pod, data.process_kprobe.process.binary as binary, data.process_kprobe.function_name as function, data.process_kprobe.message as message
      | filter data.process_kprobe.policy_name in ["monitor-kernel-modules", "bpf-activity"]
      | sort @timestamp desc
      | limit 1000
    EOT

    # Use to tune export filters and track log volume; an empty namespace is the host
    "event-volume" = <<-EOT
      filter @logStream like /\.export-stdout$/
      | fields coalesce(data.process_exec.process.pod.namespace, data.process_exit.process.pod.namespace, data.process_kprobe.process.pod.namespace) as namespace, coalesce(data.process_exec.process.binary, data.process_exit.process.binary, data.process_kprobe.process.binary) as binary
      | stats count(*) as events by namespace, binary
      | sort events desc
      | limit 100
    EOT

    "agent-warnings-and-errors" = <<-EOT
      fields @timestamp, @logStream, `log`
      | filter @logStream like /\.tetragon$/ and `log` like /(?i)level=(warn|error|fatal|panic)/
      | sort @timestamp desc
      | limit 1000
    EOT
  }
}

resource "aws_cloudwatch_query_definition" "tetragon" {
  for_each = local.tetragon_enabled ? local.tetragon_query_definitions : {}

  name            = "${local.eks_cluster_name}/tetragon/${each.key}"
  log_group_names = [module.tetragon_log_group[0].cloudwatch_log_group_name]
  query_string    = each.value
}
