module "kyverno_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "kyverno"
  workload = "system"
}

module "cluster_autoscaler_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "cluster-autoscaler"
  workload = "system"
}

module "aws_cloudwatch_observability_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "aws-cloudwatch-observability"
  workload = "system"
}

module "prometheus_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "prometheus"
  workload = "system"
}

module "fluent_bit_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "fluent-bit"
  workload = "system"
}

module "cert_manager_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "cert-manager"
  workload = "system"
}

module "karpenter_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "karpenter"
  workload = "system"
}

module "external_dns_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "external-dns"
  workload = "system"
}

module "external_secrets_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "external-secrets"
  workload = "system"
}

module "shared_services_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "shared-services"
  workload = "system"
}

module "keda_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "keda"
  workload = "system"
}

module "metrics_server_namespace" {
  source = "./modules/kubernetes/namespace"

  name     = "metrics-server"
  workload = "system"
}

module "tetragon_namespace" {
  count = local.tetragon_enabled ? 1 : 0

  source = "./modules/kubernetes/namespace"

  name     = local.tetragon_namespace
  workload = "system"
  # The agent runs privileged with the host network, /proc and BPF filesystem on every node
  pod_security_mode = "privileged"

  # Kyverno must exclude the namespace before creation, or it generates a default-deny NetworkPolicy
  depends_on = [helm_release.kyverno_policies]
}
