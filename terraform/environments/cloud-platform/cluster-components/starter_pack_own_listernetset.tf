# resource "kubernetes_namespace_v1" "starter-pack-with-own-listenerset" {
#   metadata {
#     name = "starter-pack-with-own-listenerset"
#     labels = {
#       "pod-security.kubernetes.io/enforce" = "restricted"
#     }
#   }
# }

# resource "kubernetes_manifest" "starter-pack-own-listenerset" {
#   manifest = yamldecode(<<-YAML
#     apiVersion: gateway.networking.k8s.io/v1
#     kind: ListenerSet
#     metadata:
#       name: starter-pack-own-listenerset
#       namespace: starter-pack-with-own-listenerset
#       annotations:
#         cert-manager.io/cluster-issuer: letsencrypt-production
#     spec:
#       parentRef:
#         group: gateway.networking.k8s.io
#         kind: Gateway
#         name: default
#         namespace: envoy-gateway-system
#       listeners:
#         - name: https
#           protocol: HTTPS
#           port: 443
#           hostname: "own-listenerset.${local.cluster_domain}"
#           tls:
#             mode: Terminate
#             certificateRefs:
#               - group: ""
#                 kind: Secret
#                 name: own-listenerset-certificate
#           allowedRoutes:
#             namespaces:
#               from: All
#             kinds:
#               - group: gateway.networking.k8s.io
#                 kind: HTTPRoute
#   YAML
#   )
# }

# module "starter_pack_own_listenerset" {
#   count            = 1
#   source           = "github.com/ministryofjustice/container-platform-terraform-starter-pack?ref=8f889396eff1451a6651edfc1ea72fbc800701a7" #1.3.0
#   enable_httproute = true
#   hostnames        = ["own-listenerset.${local.cluster_domain}"]
#   namespace        = kubernetes_namespace_v1.starter-pack-with-own-listenerset.metadata[0].name
#   image_repository = format("%s.dkr.ecr.%s.amazonaws.com/cloud-platform/container-platform-terraform-starter-pack", data.aws_caller_identity.current.account_id, data.aws_region.current.region)
#   image_tag        = "1.3.0"
#   listenerset_name = kubernetes_manifest.starter-pack-own-listenerset.manifest["metadata"]["name"]
#   listenerset_namespace = kubernetes_manifest.starter-pack-own-listenerset.manifest["metadata"]["namespace"]
# }

# resource "kubernetes_manifest" "enable_http2_alpn" {
#   manifest = {
#     apiVersion = "gateway.envoyproxy.io/v1alpha1"
#     kind       = "ClientTrafficPolicy"
#     metadata = {
#       name      = "enable-http2-alpn"
#       namespace = "envoy-gateway-system"
#     }
#     spec = {
#       targetRefs = [
#         {
#           group = "gateway.networking.k8s.io"
#           kind  = "Gateway"
#           name  = "default"
#         }
#       ]
#       tls = {
#         alpnProtocols = [
#           "h2",
#           "http/1.1"
#         ]
#       }
#     }
#   }
# }

# resource "kubernetes_namespace_v1" "starter-pack-with-own-listenerset-2" {
#   metadata {
#     name = "starter-pack-with-own-listenerset-2"
#     labels = {
#       "pod-security.kubernetes.io/enforce" = "restricted"
#     }
#   }
# }

# resource "kubernetes_manifest" "starter-pack-own-listenerset-2" {
#   manifest = yamldecode(<<-YAML
#     apiVersion: gateway.networking.k8s.io/v1
#     kind: ListenerSet
#     metadata:
#       name: starter-pack-own-listenerset-2
#       namespace: starter-pack-with-own-listenerset-2
#       annotations:
#         cert-manager.io/cluster-issuer: letsencrypt-production
#     spec:
#       parentRef:
#         group: gateway.networking.k8s.io
#         kind: Gateway
#         name: default
#         namespace: envoy-gateway-system
#       listeners:
#         - name: https
#           protocol: HTTPS
#           port: 443
#           hostname: "own-listenerset-2.${local.cluster_domain}"
#           tls:
#             mode: Terminate
#             certificateRefs:
#               - group: ""
#                 kind: Secret
#                 name: own-listenerset-2-certificate
#           allowedRoutes:
#             namespaces:
#               from: All
#             kinds:
#               - group: gateway.networking.k8s.io
#                 kind: HTTPRoute
#   YAML
#   )
# }

# module "starter_pack_own_listenerset_2" {
#   count            = 1
#   source           = "github.com/ministryofjustice/container-platform-terraform-starter-pack?ref=8f889396eff1451a6651edfc1ea72fbc800701a7" #1.3.0
#   enable_httproute = true
#   hostnames        = ["own-listenerset-2.${local.cluster_domain}"]
#   namespace        = kubernetes_namespace_v1.starter-pack-with-own-listenerset-2.metadata[0].name
#   image_repository = format("%s.dkr.ecr.%s.amazonaws.com/cloud-platform/container-platform-terraform-starter-pack", data.aws_caller_identity.current.account_id, data.aws_region.current.region)
#   image_tag        = "1.3.0"
#   listenerset_name = kubernetes_manifest.starter-pack-own-listenerset-2.manifest["metadata"]["name"]
#   listenerset_namespace = kubernetes_manifest.starter-pack-own-listenerset-2.manifest["metadata"]["namespace"]
# }