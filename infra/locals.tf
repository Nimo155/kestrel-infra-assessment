# Pinned Helm chart versions, verified against the upstream repos with
# `helm search repo <chart> --versions`. One place to bump them.
locals {
  chart_versions = {
    ingress_nginx    = "4.15.1"
    vault            = "0.35.0"
    external_secrets = "2.15.0"
  }
}
