# resource "kubernetes_manifest" "coraza_validator_selfsigned" {
#   manifest = yamldecode(<<-YAML
#     apiVersion: cert-manager.io/v1
#     kind: Issuer
#     metadata:
#       name: coraza-validator-selfsigned
#       namespace: envoy-gateway-system
#     spec:
#       selfSigned: {}
#   YAML
#   )
# }

# resource "kubernetes_manifest" "coraza_validator_ca_certificate" {
#   manifest = yamldecode(<<-YAML
#     apiVersion: cert-manager.io/v1
#     kind: Certificate
#     metadata:
#       name: coraza-validator-ca
#       namespace: envoy-gateway-system
#     spec:
#       isCA: true
#       commonName: coraza-validator-ca
#       secretName: coraza-validator-ca
#       issuerRef:
#         name: coraza-validator-selfsigned
#         kind: Issuer
#   YAML
#   )

#   wait {
#     condition {
#       type   = "Ready"
#       status = "True"
#     }
#   }

#   depends_on = [
#     kubernetes_manifest.coraza_validator_selfsigned
#   ]
# }

# resource "kubernetes_manifest" "coraza_validator_ca_issuer" {
#   manifest = yamldecode(<<-YAML
#     apiVersion: cert-manager.io/v1
#     kind: Issuer
#     metadata:
#       name: coraza-validator-ca
#       namespace: envoy-gateway-system
#     spec:
#       ca:
#         secretName: coraza-validator-ca
#   YAML
#   )

#   wait {
#     condition {
#       type   = "Ready"
#       status = "True"
#     }
#   }

#   depends_on = [
#     kubernetes_manifest.coraza_validator_ca_certificate
#   ]
# }

# resource "kubernetes_manifest" "coraza_validator_certificate" {
#   manifest = yamldecode(<<-YAML
#     apiVersion: cert-manager.io/v1
#     kind: Certificate
#     metadata:
#       name: coraza-validator
#       namespace: envoy-gateway-system
#     spec:
#       secretName: coraza-validator-tls
#       dnsNames:
#         - coraza-validator.envoy-gateway-system.svc
#         - coraza-validator.envoy-gateway-system.svc.cluster.local
#       issuerRef:
#         name: coraza-validator-ca
#         kind: Issuer
#   YAML
#   )

#   wait {
#     condition {
#       type   = "Ready"
#       status = "True"
#     }
#   }

#   depends_on = [
#     kubernetes_manifest.coraza_validator_ca_issuer
#   ]
# }