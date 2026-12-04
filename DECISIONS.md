# Decisions

## 1. Two decisions that could have gone the other way

### Cluster creation: shell script, not OpenTofu

- Options: (a) let OpenTofu create the kind cluster too, via a kind provider; (b) a small shell script creates the cluster, and OpenTofu manages only what runs inside it.
- Picked: (b). `scripts/create-cluster.sh` creates the cluster; `infra/` manages namespaces and the Helm add-ons.
- Why: the kubernetes and helm providers need a kubeconfig for a cluster that already exists. Having one `tofu apply` both create and configure the cluster means the providers are configured before their target exists, which is a known anti-pattern and usually forces a fragile two-phase apply.
- Gave up: a single `tofu apply` that does everything, and tracking the cluster's lifecycle in state. The idempotent script plus `make up` cover that in practice.

### Secrets store: ClusterSecretStore, not per-namespace SecretStore

- Options: (a) one cluster-wide `ClusterSecretStore`; (b) a `SecretStore` in each namespace.
- Picked: (a). Both environments read the same Vault, so one store centralises the connection; each environment's `ExternalSecret` points at its own path for a different value.
- Gave up: per-namespace isolation. A ClusterSecretStore is a shared trust boundary and its Vault token lives in one namespace. In a stricter multi-tenant setup I would use namespaced SecretStores so each team owns its Vault auth.

## 2. Scanner findings (trivy config)

Corrected:

- The scan first reported a HIGH "default security context" (KSV-0118) on the prod Deployment. That was a false positive: trivy was reading the Kustomize patch fragments on their own, and a patch fragment does not repeat the base's security context. Scanning the rendered output (`kustomize build`) shows 0 HIGH/CRITICAL, so CI scans the rendered manifests.

Left, with reasons:

- KSV-0020 (LOW, UID <= 10000) and KSV-0021 (LOW, GID <= 10000): we run as each image's own non-root user (podinfo uid 100, redis uid 999). Forcing a UID above 10000 would break file ownership inside the official images for no real gain. Non-root, dropped capabilities and a read-only root filesystem are the protections that matter here.
- KSV-0125 (MEDIUM, restrict images to trusted registries): we use official public images (ghcr.io/stefanprodan/podinfo, Docker Hub redis). The check expects an allowlist of private registries, which does not apply to a local build. In production I would mirror images to a private registry and enforce it.

## 3. Secret changes: when does the running pod see it?

Tested on staging. I changed `API_KEY` in Vault and watched what happened:

- The Kubernetes Secret `kestrel-api-secrets` updated about 35 seconds later (the ExternalSecret `refreshInterval` is `1m`).
- The running pod did not see the new value. `KESTREL_API_KEY` is injected as an env var from that Secret, and env vars are set once at container start; they are not updated when the Secret changes.
- After `kubectl rollout restart`, the new pod started with the new value.

So Vault to Secret propagates within about a minute, but a running pod keeps the old value until it restarts.

Fix: for env-var secrets, run a controller such as Stakater Reloader that watches the Secret and triggers a rolling restart when it changes, or mount the secret as a file and have the app re-read it. I would add Reloader so a rotated value takes effect without a manual restart.

## 4. Vault dev mode

Why it is fine on a laptop: dev mode is a single in-memory Vault, auto-unsealed, with a known root token and no setup. It is ephemeral and holds only throwaway values, which suits a disposable local environment.

First two things I would change before production:

1. Stop running dev mode. Run Vault with persistent storage, properly initialised and sealed, with real auto-unseal (for example a cloud KMS or Vault Transit), and no in-memory data or hardcoded root token.
2. Replace token auth with Kubernetes auth, so External Secrets authenticates with a ServiceAccount instead of a static root token in a Secret, with least-privilege Vault policies scoping each environment to its own path, over TLS.

## 5. Known gaps (in the order I would fix them)

1. Secret rotation does not reach running pods automatically, because the env var is static. Add Reloader, or mount the secret as a file, so a rotated value takes effect without a manual restart (see section 3).
2. Vault dev mode and a static root token. Move to a real Vault with Kubernetes auth and least-privilege policies before any non-local use (see section 4).
3. No NetworkPolicies. Pods can reach anything; add a default-deny plus explicit allows, and enforce Pod Security "restricted" on the app namespaces, to limit blast radius.
4. Polish: images are pinned by tag rather than digest, there is no PodDisruptionBudget for the prod api, and the standard `app.kubernetes.io` labels are not set. These help reproducibility, availability and convention but are not urgent for a local build.
5. Ingress controller: I chose ingress-nginx for its maturity and its well-documented kind setup, but the ecosystem is moving towards the Gateway API, so for production I would evaluate migrating to it.
