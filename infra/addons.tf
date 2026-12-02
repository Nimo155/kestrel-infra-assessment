# ingress-nginx: routes external HTTP from the laptop into the cluster.
# Configured for kind (hostPort + ingress-ready nodeSelector) via its values file.
resource "helm_release" "ingress_nginx" {
  name             = "ingress-nginx"
  repository       = "https://kubernetes.github.io/ingress-nginx"
  chart            = "ingress-nginx"
  version          = local.chart_versions.ingress_nginx
  namespace        = "ingress-nginx"
  create_namespace = true

  values = [file("${path.module}/values/ingress-nginx.yaml")]
}

# HashiCorp Vault in dev mode: a single in-memory instance, auto-unsealed, with a
# known root token so the seed script can write the API key. Dev only, never prod.
# The Vault injector is disabled because secrets reach pods via External Secrets.
resource "helm_release" "vault" {
  name       = "vault"
  repository = "https://helm.releases.hashicorp.com"
  chart      = "vault"
  version    = local.chart_versions.vault
  namespace  = kubernetes_namespace_v1.app["platform"].metadata[0].name

  set = [
    { name = "server.dev.enabled", value = "true" },
    { name = "server.dev.devRootToken", value = "root" },
    { name = "injector.enabled", value = "false" },
  ]
}

# External Secrets Operator: syncs secrets out of Vault into Kubernetes Secrets
# that the pods consume. Installs its own CRDs.
resource "helm_release" "external_secrets" {
  name             = "external-secrets"
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  version          = local.chart_versions.external_secrets
  namespace        = "external-secrets"
  create_namespace = true

  set = [
    { name = "installCRDs", value = "true" },
  ]
}
