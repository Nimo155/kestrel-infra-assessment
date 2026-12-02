# Both providers talk to the local kind cluster through its kubeconfig context.
# The cluster is created first by scripts/create-cluster.sh, so the context
# already exists when OpenTofu runs (see DECISIONS.md for why the cluster is
# bootstrapped by a script rather than OpenTofu).
# State is kept local (default backend); *.tfstate is gitignored.

provider "kubernetes" {
  config_path    = pathexpand("~/.kube/config")
  config_context = "kind-kestrel"
}

provider "helm" {
  kubernetes = {
    config_path    = pathexpand("~/.kube/config")
    config_context = "kind-kestrel"
  }
}
