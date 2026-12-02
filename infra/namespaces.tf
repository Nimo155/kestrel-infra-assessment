# Namespaces for Vault (platform) and the two app environments.
# ingress-nginx and external-secrets get their own namespaces via their Helm
# releases (create_namespace = true in addons.tf).
resource "kubernetes_namespace_v1" "app" {
  for_each = toset(["platform", "kestrel-staging", "kestrel-prod"])

  metadata {
    name = each.value
  }
}
