# resource "kubernetes_manifest" "coraza_validator_deployment" {
#   manifest = yamldecode(<<-YAML
#     apiVersion: apps/v1
#     kind: Deployment
#     metadata:
#       name: coraza-validator
#       namespace: envoy-gateway-system
#     spec:
#       replicas: 2
#       selector:
#         matchLabels:
#           app: coraza-validator
#       template:
#         metadata:
#           labels:
#             app: coraza-validator
#         spec:
#           automountServiceAccountToken: false

#           containers:
#             - name: validator
#               image: kytruong098/coraza-admission-webhook:0.1.3

#               ports:
#                 - name: https
#                   containerPort: 8443

#               securityContext:
#                 runAsNonRoot: true
#                 allowPrivilegeEscalation: false
#                 readOnlyRootFilesystem: true
#                 capabilities:
#                   drop:
#                     - ALL

#               resources:
#                 requests:
#                   cpu: 100m
#                   memory: 128Mi
#                 limits:
#                   cpu: "1"
#                   memory: 512Mi

#               readinessProbe:
#                 httpGet:
#                   path: /healthz
#                   port: https
#                   scheme: HTTPS

#               livenessProbe:
#                 httpGet:
#                   path: /healthz
#                   port: https
#                   scheme: HTTPS

#               volumeMounts:
#                 - name: tls
#                   mountPath: /certs
#                   readOnly: true

#                 - name: coraza-cp-config
#                   mountPath: /etc/coraza/cp
#                   readOnly: true

#                 - name: tmp
#                   mountPath: /tmp

#           volumes:
#             - name: tls
#               secret:
#                 secretName: coraza-validator-tls

#             - name: coraza-cp-config
#               configMap:
#                 name: coraza-cp-config

#             - name: tmp
#               emptyDir:
#                 sizeLimit: 64Mi
#   YAML
#   )

#   depends_on = [
#     kubernetes_manifest.coraza_validator_certificate
#   ]
# }

# resource "kubernetes_manifest" "coraza_validator_service" {
#   manifest = yamldecode(<<-YAML
#     apiVersion: v1
#     kind: Service
#     metadata:
#       name: coraza-validator
#       namespace: envoy-gateway-system
#     spec:
#       selector:
#         app: coraza-validator
#       ports:
#         - name: https
#           port: 443
#           targetPort: https
#   YAML
#   )
# }

# resource "kubernetes_manifest" "coraza_validator_webhook" {
#   manifest = yamldecode(<<-YAML
#     apiVersion: admissionregistration.k8s.io/v1
#     kind: ValidatingWebhookConfiguration
#     metadata:
#       name: coraza-validator
#       annotations:
#         cert-manager.io/inject-ca-from: envoy-gateway-system/coraza-validator

#     webhooks:
#       - name: coraza-validator.container-platform.service.justice.gov.uk

#         admissionReviewVersions:
#           - v1

#         sideEffects: None
#         failurePolicy: Fail
#         timeoutSeconds: 5

#         namespaceSelector:
#           matchLabels:
#             coraza-validation: enabled

#         rules:
#           - operations:
#               - CREATE
#               - UPDATE
#             apiGroups:
#               - gateway.envoyproxy.io
#             apiVersions:
#               - v1alpha1
#             resources:
#               - envoyextensionpolicies
#             scope: Namespaced

#         clientConfig:
#           service:
#             name: coraza-validator
#             namespace: envoy-gateway-system
#             path: /validate
#             port: 443
#   YAML
#   )

#   computed_fields = [
#     "webhooks[0].clientConfig.caBundle"
#   ]

#   depends_on = [
#     kubernetes_manifest.coraza_validator_certificate,
#     kubernetes_manifest.coraza_validator_deployment,
#     kubernetes_manifest.coraza_validator_service
#   ]
# }