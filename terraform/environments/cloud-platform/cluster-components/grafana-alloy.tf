locals {
  # The flags are not an opt-in for other clusters, including ephemeral development clusters.
  alloy_pilot      = local.business_units.octo.alloy_pilot.nonlive
  alloy_octo       = local.cluster_name == "container-platform-octo-nonlive"
  alloy_logs       = local.alloy_octo && local.alloy_pilot.synthetic_logs
  alloy_metrics    = local.alloy_octo && local.alloy_pilot.pod_metrics
  alloy_enabled    = local.alloy_logs || local.alloy_metrics
  alloy_namespaces = ["jake-hello-world-dev", "jake-hello-world-staging"]
  alloy_name       = "grafana-alloy"

  alloy_op_account = local.environment_management.account_ids["observability-platform-production"]
  alloy_secret     = "arn:aws:secretsmanager:eu-west-2:${local.alloy_op_account}:secret:grafana-cloud/ingest/${local.cluster_name}"
  alloy_security_context = {
    readOnlyRootFilesystem   = true
    allowPrivilegeEscalation = false
    capabilities             = { drop = ["ALL"] }
  }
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
          "aws:RequestTag/kubernetes-service-account" = local.alloy_name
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
  count = local.alloy_enabled ? 1 : 0

  cluster_name    = local.cluster_name
  namespace       = kubernetes_namespace_v1.alloy[0].metadata[0].name
  service_account = local.alloy_name
  role_arn        = aws_iam_role.alloy[0].arn
}

# As for Fluent Bit, allow the association to propagate before EKS admits the pod.
resource "time_sleep" "alloy_pod_identity" {
  count = local.alloy_enabled ? 1 : 0

  create_duration = "30s"
  triggers = {
    association_id = aws_eks_pod_identity_association.alloy[0].id
  }
}

# attach_metadata needs a namespace informer. Pod and log access stays namespaced in the chart.
resource "kubernetes_cluster_role_v1" "alloy" {
  count = local.alloy_enabled ? 1 : 0

  metadata {
    name = local.alloy_name
  }
  rule {
    api_groups = [""]
    resources  = ["namespaces"]
    verbs      = ["list", "watch"]
  }
}

resource "kubernetes_cluster_role_binding_v1" "alloy" {
  count = local.alloy_enabled ? 1 : 0

  metadata {
    name = local.alloy_name
  }
  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role_v1.alloy[0].metadata[0].name
  }
  subject {
    kind      = "ServiceAccount"
    name      = local.alloy_name
    namespace = kubernetes_namespace_v1.alloy[0].metadata[0].name
  }
}

resource "helm_release" "alloy" {
  count = local.alloy_enabled ? 1 : 0

  name            = local.alloy_name
  namespace       = kubernetes_namespace_v1.alloy[0].metadata[0].name
  repository      = "https://grafana.github.io/helm-charts"
  chart           = "alloy"
  version         = "1.17.0"
  atomic          = true
  cleanup_on_fail = true
  timeout         = 300

  values = [yamlencode({
    image          = { digest = "sha256:b209f37fad4426ba7ce4bc9911a5b4db3d369502543558845c7d3699fd48fb74" } # v1.23.0
    crds           = { create = false }
    configReloader = { enabled = false }
    service        = { enabled = false }
    serviceAccount = { name = local.alloy_name }
    networkPolicy  = { enabled = true, policyTypes = ["Ingress"], ingress = [], egress = [] }
    rbac = {
      namespaces = local.alloy_namespaces
      rules = concat(
        [{ apiGroups = [""], resources = ["pods"], verbs = ["get", "list", "watch"] }],
        local.alloy_logs ? [{ apiGroups = [""], resources = ["pods/log"], verbs = ["get"] }] : []
      )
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
    controller = {
      type           = "deployment"
      replicas       = 1
      updateStrategy = { type = "Recreate" }
      volumes = {
        extra = [
          { name = "credentials", emptyDir = { medium = "Memory", sizeLimit = "1Mi" } },
          { name = "storage", emptyDir = { sizeLimit = "512Mi" } }
        ]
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
    }
    alloy = {
      enableReporting = false
      securityContext = local.alloy_security_context
      # prometheus.enrich joins KSM samples to trusted Kubernetes discovery metadata.
      stabilityLevel = local.alloy_metrics ? "public-preview" : "generally-available"
      resources      = { requests = { cpu = "50m", memory = "128Mi" }, limits = { memory = "512Mi" } }
      mounts = {
        extra = [
          { name = "credentials", mountPath = "/run/grafana", readOnly = true },
          { name = "storage", mountPath = "/tmp" }
        ]
      }
      configMap = {
        content = templatefile("${path.module}/templates/grafana-alloy.alloy.tftpl", {
          cluster    = local.cluster_name
          namespaces = local.alloy_namespaces
          metrics    = local.alloy_metrics
          logs       = local.alloy_logs
        })
      }
    }
  })]

  lifecycle {
    precondition {
      condition     = !local.alloy_metrics || local.enable_amp_adot
      error_message = "Pilot metrics require the existing monitoring/kube-state-metrics Service."
    }
  }

  depends_on = [
    aws_iam_role_policy.alloy,
    time_sleep.alloy_pod_identity,
    kubernetes_cluster_role_binding_v1.alloy,
    helm_release.kube_state_metrics,
  ]
}
