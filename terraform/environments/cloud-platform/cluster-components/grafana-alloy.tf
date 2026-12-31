locals {
  # The flags are not an opt-in for other clusters, including ephemeral development clusters.
  alloy_pilot   = local.business_units.octo.alloy_pilot.nonlive
  alloy_octo    = local.cluster_name == "container-platform-octo-nonlive"
  alloy_logs    = local.alloy_octo && local.alloy_pilot.pod_logs
  alloy_metrics = local.alloy_octo && local.alloy_pilot.pod_metrics
  alloy_enabled = local.alloy_logs || local.alloy_metrics
  alloy_name    = "grafana-alloy"

  alloy_op_account = local.environment_management.account_ids["observability-platform-production"]
  alloy_secret     = "arn:aws:secretsmanager:eu-west-2:${local.alloy_op_account}:secret:grafana-cloud/ingest/${local.cluster_name}"
  alloy_security_context = {
    readOnlyRootFilesystem   = true
    allowPrivilegeEscalation = false
    capabilities             = { drop = ["ALL"] }
  }

  # Grafana's Kubernetes Monitoring chart is rendered only for its generated
  # Alloy configuration: alloy-operator, its CRDs and Alloy resources are never
  # deployed. Each collector runs from the plain Alloy chart with its own
  # least-privilege RBAC. Upgrading either chart must pass the Alloy tests.
  alloy_monitoring_chart = "4.6.4"
  alloy_chart            = "1.17.0"
  alloy_image_digest     = "sha256:b209f37fad4426ba7ce4bc9911a5b4db3d369502543558845c7d3699fd48fb74" # v1.23.0

  # Collectors and the stable pod labels that select them. alloy-cluster is the
  # only collector that scrapes annotated application pods.
  alloy_collectors = { for name, collector in {
    # One per node: that node's kubelet, cAdvisor, probes, node-exporter and pod logs.
    "alloy-node" = {
      enabled = local.alloy_enabled, render = "node", metrics = local.alloy_metrics, logs = local.alloy_logs, otlp = false
      # Tolerate every taint so that every node's kubelet is scraped.
      controller = { type = "daemonset", tolerations = [{ operator = "Exists" }] }
      resources  = { requests = { cpu = "100m", memory = "256Mi" }, limits = { memory = "1Gi" } }
    }
    # Clustered: KSM, the API server, annotated pods and platform Services, and Alloy's own metrics.
    "alloy-cluster" = {
      enabled    = local.alloy_metrics, render = "cluster", metrics = true, logs = false, otlp = false
      controller = { type = "statefulset", replicas = 2 }
      resources  = { requests = { cpu = "250m", memory = "512Mi" }, limits = { memory = "2Gi" } }
    }
    # A single instance, so that Kubernetes events are not duplicated.
    "alloy-events" = {
      enabled    = local.alloy_logs, render = "cluster", metrics = false, logs = true, otlp = false
      controller = { type = "deployment", replicas = 1, updateStrategy = { type = "Recreate" } }
      resources  = { requests = { cpu = "50m", memory = "128Mi" }, limits = { memory = "512Mi" } }
    }
    # In-cluster OTLP receiver behind a ClusterIP Service.
    "alloy-receiver" = {
      enabled    = local.alloy_enabled, render = null, metrics = local.alloy_metrics, logs = local.alloy_logs, otlp = true
      controller = { type = "deployment", replicas = 2 }
      resources  = { requests = { cpu = "100m", memory = "256Mi" }, limits = { memory = "1Gi" } }
    }
  } : name => merge(collector, { pod_labels = { "app.kubernetes.io/name" = "alloy", "app.kubernetes.io/instance" = name } }) if collector.enabled }
  alloy_cluster_labels = { "app.kubernetes.io/name" = "alloy", "app.kubernetes.io/instance" = "alloy-cluster" }

  # Only these discovery rules and settings change the chart's feature defaults.
  # The chart's default job labels are kept for Grafana Cloud Kubernetes Monitoring.
  # Service discovery cannot verify the namespace of the backends. Only trust
  # platform-managed namespaces; tenants always opt in on the pod itself.
  alloy_service_namespaces = concat([
    "cert-manager", "envoy-gateway-system", "external-dns", "gatekeeper-system",
    "kube-system", "logging", "monitoring", "opentelemetry-operator-system",
  ], local.enable_cloudwatch_observability ? ["amazon-cloudwatch"] : [])

  alloy_node_local = <<-EOT
    rule {
      source_labels = ["__meta_kubernetes_node_name"]
      regex         = sys.env("K8S_NODE_NAME")
      action        = "keep"
    }
  EOT
  alloy_kubelet    = { enabled = true, metricsTuning = { useDefaultAllowList = false }, extraDiscoveryRules = local.alloy_node_local }
  alloy_renders = {
    node = {
      clusterMetrics = {
        enabled         = local.alloy_metrics
        collector       = "alloy-node"
        kubelet         = local.alloy_kubelet
        kubeletResource = local.alloy_kubelet
        kubeletProbes   = local.alloy_kubelet
        cadvisor = merge(local.alloy_kubelet, {
          metricsTuning = {
            useDefaultAllowList      = false
            dropEmptyContainerLabels = false
            dropEmptyImageLabels     = false
            # Helm replaces lists, so retain the chart defaults alongside container writable layers.
            keepPhysicalFilesystemDevices = ["mmcblk.p.+", "nvme.+", "rbd.+", "sd.+", "vd.+", "xvd.+", "dasd.+", "overlay.+"]
          }
        })
        apiServer          = { enabled = false }
        kube-state-metrics = { enabled = false }
      }
      hostMetrics = {
        enabled = local.alloy_metrics
        linuxHosts = {
          enabled             = true
          collector           = "alloy-node"
          namespace           = "monitoring"
          labelMatchers       = { "app.kubernetes.io/name" = "prometheus-node-exporter" }
          metricsTuning       = { useDefaultAllowList = false }
          extraDiscoveryRules = replace(local.alloy_node_local, "__meta_kubernetes_node_name", "__meta_kubernetes_pod_node_name")
        }
      }
      # Gatekeeper requires the restricted pod security standard on grafana-alloy,
      # which forbids the hostPath mounts needed to read node log files. Each
      # node's collector streams its own pods' logs through the API server.
      podLogsViaKubernetesApi = {
        enabled   = local.alloy_logs
        collector = "alloy-node"
        # Index labels are a fixed set from pod metadata. Pod annotations
        # cannot add labels or replace the discovered namespace.
        extraDiscoveryRules = <<-EOT
          rule {
            source_labels = ["__meta_kubernetes_namespace"]
            target_label  = "namespace"
          }
          rule {
            source_labels = ["__meta_kubernetes_pod_node_name"]
            target_label  = "node"
          }
          rule {
            source_labels = ["__meta_kubernetes_pod_controller_kind"]
            target_label  = "controller_kind"
          }
          rule {
            source_labels = ["__meta_kubernetes_pod_controller_name"]
            target_label  = "controller"
          }
          rule {
            action = "labelkeep"
            regex  = "__.+|namespace|pod|container|job|service_name|service_namespace|service_instance_id|app_kubernetes_io_name|tmp_container_runtime|node|controller_kind|controller"
          }
        EOT
        structuredMetadata = {
          "k8s.pod.name" = "k8s.pod.name", pod = "pod", "service.instance.id" = "service.instance.id"
          node           = "node", controller_kind = "controller_kind", controller = "controller"
        }
      }
      selfReporting = { enabled = false }
      collectors = {
        # Clustering satisfies the chart's validation only. The DaemonSet runs
        # without clustering, so each pod keeps every target on its own node.
        "alloy-node" = { presets = ["daemonset"], alloy = { clustering = { enabled = true } } }
      }
    }
    cluster = {
      clusterMetrics = {
        enabled         = local.alloy_metrics
        collector       = "alloy-cluster"
        kubelet         = { enabled = false }
        kubeletResource = { enabled = false }
        kubeletProbes   = { enabled = false }
        cadvisor        = { enabled = false }
        apiServer       = { enabled = true, metricsTuning = { useDefaultAllowList = false } }
        kube-state-metrics = {
          discoveryType = "pod"
          namespace     = "monitoring"
          labelMatchers = { "app.kubernetes.io/name" = "kube-state-metrics" }
          metricsTuning = { useDefaultAllowList = false }
          # Object labels and annotations are workload-controlled.
          extraMetricProcessingRules = <<-EOT
            rule {
              action = "labeldrop"
              regex  = "label_.+|annotation_.+"
            }
          EOT
        }
      }
      annotationAutodiscovery = {
        enabled   = local.alloy_metrics
        collector = "alloy-cluster"
        # The annotations ADOT and off-the-shelf charts already use.
        annotations = {
          scrape            = "prometheus.io/scrape"
          metricsPath       = "prometheus.io/path"
          metricsPortNumber = "prometheus.io/port"
          metricsScheme     = "prometheus.io/scheme"
        }
        # Never send Alloy's service account token to application pods.
        bearerToken = { enabled = false }
        # Dedicated jobs cover Alloy, KSM and node-exporter.
        excludeNamespaces = [local.alloy_name]
        # The chart appends these rules to both pod and Service discovery.
        extraDiscoveryRules = <<-EOT
          // Keep pods in any namespace, but never tenant Services or ExternalName aliases.
          rule {
            source_labels = ["__meta_kubernetes_pod_name", "__meta_kubernetes_service_type", "__meta_kubernetes_namespace"]
            regex         = ".+;;.+|;(ClusterIP|LoadBalancer|NodePort);(${join("|", local.alloy_service_namespaces)})"
            action        = "keep"
          }
          %{for role in ["pod", "service"]~}
          rule {
            source_labels = ["__meta_kubernetes_namespace", "__meta_kubernetes_${role}_label_app_kubernetes_io_name"]
            regex         = "monitoring;(kube-state-metrics|prometheus-node-exporter)"
            action        = "drop"
          }
          %{endfor~}
          // Pods without an explicit port must expose a port named metrics.
          rule {
            source_labels = ["__meta_kubernetes_service_name", "__meta_kubernetes_pod_annotation_prometheus_io_port", "__meta_kubernetes_pod_container_port_name"]
            regex         = ".+;.*;.*|;;metrics|;[0-9]+;.*"
            action        = "keep"
          }
          // An explicit port points every container at one address. Replace only
          // the chart's container-based job fallback, then remove the container.
          rule {
            source_labels = [
              "__meta_kubernetes_pod_annotation_prometheus_io_port",
              "__meta_kubernetes_pod_annotation_k8s_grafana_com_job",
              "__meta_kubernetes_pod_label_app_kubernetes_io_name",
              "__meta_kubernetes_pod_label_app",
              "__meta_kubernetes_pod_name",
            ]
            regex         = "[0-9]+;;;;([^;]+)"
            target_label  = "job"
          }
          rule {
            source_labels = ["__meta_kubernetes_pod_annotation_prometheus_io_port"]
            regex         = "[0-9]+"
            target_label  = "container"
            replacement   = ""
          }
        EOT
      }
      integrations = {
        collector = "alloy-cluster"
        alloy = {
          instances = local.alloy_metrics ? [{
            name           = "alloy"
            namespaces     = [local.alloy_name]
            labelSelectors = { "app.kubernetes.io/name" = "alloy" }
            metrics        = { tuning = { useDefaultAllowList = false } }
          }] : []
        }
      }
      clusterEvents = {
        enabled   = local.alloy_logs
        collector = "alloy-events"
        # Kubernetes requires an event's involved object namespace to match its
        # own only for legacy events without an action. Anyone who can create
        # events.k8s.io Events could name another namespace, so those are
        # namespace-less and keep the claim as untrusted structured metadata.
        extraLogProcessingStages = <<-EOT
          stage.logfmt {
            mapping = { "event_action" = "action" }
          }
          stage.labels {
            values = { event_action = "" }
          }
          stage.match {
            selector = "{event_action=~\".+\", namespace=~\".+\"}"

            stage.structured_metadata {
              values = { object_namespace = "namespace" }
            }
            stage.label_drop {
              values = ["namespace"]
            }
          }
          stage.label_drop {
            values = ["event_action"]
          }
        EOT
      }
      selfReporting = { enabled = local.alloy_metrics, collector = "alloy-cluster" }
      collectors = { for name, presets in {
        "alloy-cluster" = ["clustered", "statefulset"]
        "alloy-events"  = ["singleton"]
      } : name => { presets = presets, controller = { replicas = local.alloy_collectors[name].controller.replicas } } if contains(keys(local.alloy_collectors), name) }
    }
  }

  # Exact edits to the rendered features. Each is counted below, so a chart
  # upgrade that changes the rendered text fails the plan.
  alloy_patches = {
    # Verify kubelet serving certificates against the cluster CA by node IP.
    kubelet_tls = ["insecure_skip_verify = true\n      server_name = \"kubernetes\"", "insecure_skip_verify = false"]
    # Each node's collector watches only its own pods.
    node_pods = [
      "  discovery.kubernetes \"pods\" {\n    role = \"pod\"\n  } // discovery.kubernetes \"pods\"\n\n  discovery.relabel \"filtered_pods\" {",
      "  discovery.kubernetes \"pods\" {\n    role = \"pod\"\n    selectors {\n      role  = \"pod\"\n      field = \"spec.nodeName=\" + sys.env(\"K8S_NODE_NAME\")\n    }\n  } // discovery.kubernetes \"pods\"\n\n  discovery.relabel \"filtered_pods\" {",
    ]
    # Both annotation jobs must keep the discovered namespace and never follow
    # redirects to a different workload under the original target's labels.
    honor_labels = ["honor_labels = true", "honor_labels = false\n    follow_redirects = false"]
    skip_verify  = ["insecure_skip_verify = true", "insecure_skip_verify = false"]
    alloy_metrics = [
      "alloy_integration \"integration\" {\n  metrics_destinations = [\n    prometheus.remote_write.mimir.receiver,",
      "alloy_integration \"integration\" {\n  metrics_destinations = [\n    prometheus.relabel.alloy.receiver,",
    ]
    self_reporting = [
      "  forward_to = [\n    prometheus.remote_write.mimir.receiver,\n  ]\n} // prometheus.relabel \"kubernetes_monitoring_telemetry\"",
      "  forward_to = [\n    prometheus.relabel.alloy.receiver,\n  ]\n} // prometheus.relabel \"kubernetes_monitoring_telemetry\"",
    ]
    metrics = ["prometheus.remote_write.mimir.receiver", "prometheus.relabel.sanitise.receiver"]
    logs    = ["loki.write.loki.receiver", "loki.process.sanitise.receiver"]
  }
  alloy_patch_counts = {
    "alloy-node" = {
      kubelet_tls = local.alloy_metrics ? 4 : 0, node_pods = local.alloy_logs ? 1 : 0, honor_labels = 0
      skip_verify = local.alloy_metrics ? 5 : 0, alloy_metrics = 0, self_reporting = 0
      metrics     = local.alloy_metrics ? 2 : 0, logs = local.alloy_logs ? 1 : 0
    }
    "alloy-cluster" = {
      kubelet_tls = 0, node_pods = 0, honor_labels = 2, skip_verify = 2, alloy_metrics = 1, self_reporting = 1, metrics = 4, logs = 0
    }
    "alloy-events" = {
      kubelet_tls = 0, node_pods = 0, honor_labels = 0, skip_verify = 0, alloy_metrics = 0, self_reporting = 0, metrics = 0, logs = 1
    }
    "alloy-receiver" = {
      kubelet_tls = 0, node_pods = 0, honor_labels = 0, skip_verify = 0, alloy_metrics = 0, self_reporting = 0, metrics = 0, logs = 0
    }
  }

  # Rendered ConfigMaps by name, without the release prefix.
  alloy_rendered = merge([for render in data.helm_template.k8s_monitoring : {
    # Restore the newline that the separator consumes, which ends block scalars.
    for document in [for part in split("\n---\n", render.manifest) : try(yamldecode("${part}\n"), null)] :
    trimprefix(document.metadata.name, "k8s-monitoring-") => document.data
    if try(document.kind, "") == "ConfigMap"
  }]...)
  # Everything before the chart's destinations, which are replaced by trusted.alloy.tftpl.
  alloy_features = {
    for name, collector in local.alloy_collectors :
    name => collector.render == null ? "" : split("\n// Destination: ", local.alloy_rendered[name]["config.alloy"])[0]
  }
  alloy_found = {
    for name, features in local.alloy_features : name => {
      for patch, edit in local.alloy_patches : patch => length(split(edit[0], features)) - 1
    }
  }
  # Ordered: kubelet TLS before the general skip-verify edit, and the Alloy routes before the general metrics route.
  alloy_configs = {
    for name, features in local.alloy_features : name => join("\n", [
      replace(replace(replace(replace(replace(replace(replace(replace(features,
        local.alloy_patches.kubelet_tls[0], local.alloy_patches.kubelet_tls[1]),
        local.alloy_patches.skip_verify[0], local.alloy_patches.skip_verify[1]),
        local.alloy_patches.node_pods[0], local.alloy_patches.node_pods[1]),
        local.alloy_patches.honor_labels[0], local.alloy_patches.honor_labels[1]),
        local.alloy_patches.alloy_metrics[0], local.alloy_patches.alloy_metrics[1]),
        local.alloy_patches.self_reporting[0], local.alloy_patches.self_reporting[1]),
        local.alloy_patches.metrics[0], local.alloy_patches.metrics[1]),
      local.alloy_patches.logs[0], local.alloy_patches.logs[1]),
      templatefile("${path.module}/templates/grafana-alloy/trusted.alloy.tftpl", {
        cluster         = local.cluster_name
        alloy_namespace = local.alloy_name
        metrics         = local.alloy_collectors[name].metrics
        logs            = local.alloy_collectors[name].logs
        otlp            = local.alloy_collectors[name].otlp
        metrics_url     = "https://mimir-prod-55-cortex-gw.eu-west-2.vpce.grafana.net/api/prom/push"
        logs_url        = "https://loki-prod-035-cortex-gw.eu-west-2.vpce.grafana.net/loki/api/v1/push"
        # OTLP/HTTP only. The gateway's username is the OP production stack's
        # instance ID, which OP Terraform asserts; it is not a secret.
        otlp_url   = "https://prod-gb-south-1-otlp-gateway.eu-west-2.vpce.grafana.net/otlp"
        otlp_user  = "1907875"
        otlp_strip = "^(k8s[.].*|loki[.].*|cluster|k8s_cluster_name|namespace|pod|is_alloy|business_unit|product|environment|is_production|owner)$"
      })
    ])
  }
}

data "helm_template" "k8s_monitoring" {
  for_each = toset(distinct(compact([for collector in local.alloy_collectors : collector.render])))

  name       = "k8s-monitoring"
  namespace  = local.alloy_name
  repository = "https://grafana.github.io/helm-charts"
  chart      = "k8s-monitoring"
  version    = local.alloy_monitoring_chart

  values = [yamlencode(merge(local.alloy_renders[each.key], {
    cluster          = { name = local.cluster_name }
    "alloy-operator" = { deploy = false }
    # Required for the features to render. Discarded: see alloy_features.
    destinations = {
      mimir = { type = "prometheus", url = "https://discarded.invalid/api/prom/push", secret = { embed = true } }
      loki  = { type = "loki", url = "https://discarded.invalid/loki/api/v1/push", secret = { embed = true } }
    }
  }))]
}

resource "kubernetes_namespace_v1" "alloy" {
  count = local.alloy_enabled ? 1 : 0

  metadata {
    name   = local.alloy_name
    labels = { "pod-security.kubernetes.io/enforce" = "restricted" }
  }
}

resource "aws_iam_role" "alloy" {
  count = local.alloy_enabled ? 1 : 0

  name = "${local.cluster_name}-${local.alloy_name}"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "pods.eks.amazonaws.com" }
      Action    = ["sts:AssumeRole", "sts:TagSession"]
      Condition = {
        StringEquals = {
          "aws:RequestTag/eks-cluster-name"           = local.cluster_name
          "aws:RequestTag/kubernetes-namespace"       = local.alloy_name
          "aws:RequestTag/kubernetes-service-account" = sort(keys(local.alloy_collectors))
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "alloy" {
  count = local.alloy_enabled ? 1 : 0

  name = "read-grafana-ingest"
  role = aws_iam_role.alloy[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect   = "Allow"
        Action   = ["secretsmanager:DescribeSecret", "secretsmanager:GetSecretValue"]
        Resource = "${local.alloy_secret}-??????"
      },
      {
        Effect   = "Allow"
        Action   = "kms:Decrypt"
        Resource = "arn:aws:kms:eu-west-2:${local.alloy_op_account}:key/*"
        Condition = {
          StringEquals = { "kms:ViaService" = "secretsmanager.eu-west-2.amazonaws.com" }
          ArnLike      = { "kms:EncryptionContext:SecretARN" = "${local.alloy_secret}-??????" }
        }
      }
    ]
  })
}

resource "aws_eks_pod_identity_association" "alloy" {
  for_each = local.alloy_collectors

  cluster_name    = local.cluster_name
  namespace       = kubernetes_namespace_v1.alloy[0].metadata[0].name
  service_account = each.key
  role_arn        = aws_iam_role.alloy[0].arn
}

# As for Fluent Bit, allow the associations to propagate before EKS admits the pods.
resource "time_sleep" "alloy_pod_identity" {
  count = local.alloy_enabled ? 1 : 0

  create_duration = "30s"
  triggers = {
    association_ids = join(",", [for association in aws_eks_pod_identity_association.alloy : association.id])
  }
}

# The chart's self-reporting metrics read this file.
resource "kubernetes_config_map_v1" "alloy_release_info" {
  count = local.alloy_metrics ? 1 : 0

  metadata {
    name      = "k8s-monitoring-release-info"
    namespace = kubernetes_namespace_v1.alloy[0].metadata[0].name
  }
  data = local.alloy_rendered["release-info"]
}

resource "helm_release" "alloy" {
  for_each = local.alloy_collectors

  name            = each.key
  namespace       = kubernetes_namespace_v1.alloy[0].metadata[0].name
  repository      = "https://grafana.github.io/helm-charts"
  chart           = "alloy"
  version         = local.alloy_chart
  atomic          = true
  cleanup_on_fail = true
  timeout         = 300

  values = [yamlencode({
    image          = { digest = local.alloy_image_digest }
    crds           = { create = false }
    configReloader = { enabled = false }
    # Only the OTLP receiver has a Service, and only a ClusterIP one.
    service        = { enabled = each.value.otlp, type = "ClusterIP" }
    serviceAccount = { name = each.key }
    # Alloy's HTTP port serves only alloy-cluster, which scrapes Alloy's metrics
    # and gossips between its own replicas. OTLP is open to in-cluster pods.
    networkPolicy = {
      enabled     = true
      policyTypes = ["Ingress"]
      egress      = []
      ingress = concat(
        [{
          from  = [{ podSelector = { matchLabels = local.alloy_cluster_labels } }]
          ports = [{ port = 12345, protocol = "TCP" }]
        }],
        each.value.otlp ? [{
          from  = [{ namespaceSelector = {} }]
          ports = [{ port = 4317, protocol = "TCP" }, { port = 4318, protocol = "TCP" }]
        }] : []
      )
    }
    # Least privilege, overriding the chart default. No Secret or ConfigMap
    # access, and no nodes/proxy, which can be abused to run commands in pods
    # through the kubelet. The kubelet authorises direct /metrics/* requests as
    # the nodes/metrics subresource.
    # Alloy 1.17.0 serialises both lists under one ClusterRole rules key.
    # An empty list followed by rule items is invalid YAML. Keep both overrides
    # non-empty: namespace discovery is common to every collector.
    rbac = {
      rules        = [{ apiGroups = [""], resources = ["namespaces"], verbs = ["list", "watch"] }]
      clusterRules = local.alloy_rbac[each.key]
    }
    global = {
      podSecurityContext = {
        runAsNonRoot   = true
        runAsUser      = 65534
        runAsGroup     = 65534
        fsGroup        = 65534
        seccompProfile = { type = "RuntimeDefault" }
      }
    }
    controller = merge(each.value.controller, {
      podAnnotations = {
        "k8s.grafana.com/logs.job" = "integrations/alloy"
        # Restart pods when the role's associations change.
        "platform.justice.gov.uk/pod-identity-association" = time_sleep.alloy_pod_identity[0].id
      }
      volumes = {
        extra = concat(
          [
            { name = "credentials", emptyDir = { medium = "Memory", sizeLimit = "1Mi" } },
            { name = "storage", emptyDir = { sizeLimit = "1Gi" } }
          ],
          each.key == "alloy-cluster" ? [{ name = "release-info", configMap = { name = kubernetes_config_map_v1.alloy_release_info[0].metadata[0].name } }] : []
        )
      }
      # Resolve the partial ARN once. Only non-secret stack user IDs are read from tags.
      initContainers = [{
        name            = "load-credential"
        image           = "public.ecr.aws/aws-cli/aws-cli:2.44.1@sha256:376715c9991e3370ee6580edaf4eaf488a4d9a04274b35bd9db76771f9e0d959"
        securityContext = local.alloy_security_context
        resources       = { requests = { cpu = "10m", memory = "64Mi" }, limits = { memory = "256Mi" } }
        volumeMounts    = [{ name = "credentials", mountPath = "/tmp" }]
        env = [
          { name = "SECRET_ID", value = local.alloy_secret },
          { name = "AWS_EC2_METADATA_DISABLED", value = "true" },
          { name = "HOME", value = "/tmp" }
        ]
        command = ["/bin/sh", "-ec"]
        args = [<<-SH
          umask 077
          aws secretsmanager describe-secret --secret-id "$SECRET_ID" --output text \
            --query "[ARN, Tags[?Key=='prometheus_user_id'].Value | [0], Tags[?Key=='logs_user_id'].Value | [0]]" > /tmp/metadata
          read -r arn metrics logs < /tmp/metadata
          case "$metrics:$logs" in
            *[!0-9:]*|:*|*:) echo 'Missing or invalid Grafana Cloud user IDs' >&2; exit 1 ;;
          esac
          printf '%s' "$metrics" > /tmp/metrics
          printf '%s' "$logs" > /tmp/logs
          aws secretsmanager get-secret-value --secret-id "$arn" --query SecretString --output text > /tmp/token
        SH
        ]
      }]
    })
    alloy = {
      enableReporting = false
      securityContext = local.alloy_security_context
      # prometheus.enrich and loki.enrich join data to trusted namespace metadata.
      stabilityLevel = "public-preview"
      clustering     = { enabled = each.key == "alloy-cluster" }
      resources      = each.value.resources
      extraPorts = each.value.otlp ? [
        { name = "otlp-grpc", port = 4317, targetPort = 4317, protocol = "TCP" },
        { name = "otlp-http", port = 4318, targetPort = 4318, protocol = "TCP" }
      ] : []
      mounts = {
        extra = concat(
          [
            { name = "credentials", mountPath = "/run/grafana", readOnly = true },
            { name = "storage", mountPath = "/tmp" }
          ],
          each.key == "alloy-cluster" ? [{ name = "release-info", mountPath = "/etc/release-info", readOnly = true }] : []
        )
      }
      configMap = { content = local.alloy_configs[each.key] }
    }
  })]

  lifecycle {
    precondition {
      condition = can(regex(
        "^https://github[.]com/ministryofjustice/(observability-platform|modernisation-platform-environments)/(issues|pull)/[1-9][0-9]*(#issuecomment-[0-9]+)?$",
        trimspace(local.alloy_pilot.access_verification)
      ))
      error_message = "Record the OP Grafana access verification issue or PR URL in alloy_pilot.nonlive.access_verification before enabling either signal."
    }
    precondition {
      condition     = !local.alloy_metrics || local.enable_amp_adot
      error_message = "Pilot metrics require the existing monitoring namespace exporters."
    }
    precondition {
      condition     = local.alloy_found[each.key] == local.alloy_patch_counts[each.key]
      error_message = "The k8s-monitoring chart's rendered configuration for ${each.key} has changed: ${jsonencode(local.alloy_found[each.key])}. Review the chart upgrade and update alloy_patches."
    }
    precondition {
      condition = alltrue([for unsafe in [
        "insecure_skip_verify = true", "honor_labels = true", "remote.kubernetes.secret",
        "prometheus.remote_write.mimir", "loki.write.loki", "otelcol.exporter.prometheus.mimir", "otelcol.exporter.loki.loki",
      ] : !strcontains(local.alloy_configs[each.key], unsafe)])
      error_message = "The ${each.key} configuration skips TLS verification, honours target labels, reads Secrets or bypasses the trusted stages."
    }
  }

  depends_on = [
    aws_iam_role_policy.alloy,
    time_sleep.alloy_pod_identity,
    helm_release.kube_state_metrics,
  ]
}

locals {
  alloy_rbac = {
    for name, collector in local.alloy_collectors : name => concat(
      name == "alloy-events" ? [] : [{ apiGroups = [""], resources = ["pods"], verbs = collector.logs && name == "alloy-node" ? ["get", "list", "watch"] : ["list", "watch"] }],
      name == "alloy-node" && collector.metrics ? [
        { apiGroups = [""], resources = ["nodes"], verbs = ["list", "watch"] },
        { apiGroups = [""], resources = ["nodes/metrics"], verbs = ["get"] },
      ] : [],
      name == "alloy-node" && collector.logs ? [{ apiGroups = [""], resources = ["pods/log"], verbs = ["get"] }] : [],
      name == "alloy-cluster" ? [
        { apiGroups = [""], resources = ["services"], verbs = ["list", "watch"] },
        { apiGroups = ["discovery.k8s.io"], resources = ["endpointslices"], verbs = ["list", "watch"] },
        { nonResourceURLs = ["/metrics"], verbs = ["get"] },
      ] : [],
      name == "alloy-events" ? [{ apiGroups = [""], resources = ["events"], verbs = ["list", "watch"] }] : [],
      # k8sattributes resolves Deployment names through ReplicaSets.
      name == "alloy-receiver" ? [{ apiGroups = ["apps"], resources = ["replicasets"], verbs = ["list", "watch"] }] : [],
    )
  }
}
