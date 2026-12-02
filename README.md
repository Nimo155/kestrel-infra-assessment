# Kestrel Platform - Local Setup

A local copy of the Kestrel platform on Kubernetes. One command brings up a
staging and a production environment on your laptop, with no cloud account.

## What gets deployed

A small stack, deployed twice (staging and prod namespaces):

```
browser -> ingress-nginx -> kestrel-web -> kestrel-api -> redis
                                               ^
                                   KESTREL_API_KEY from Vault
                                   via External Secrets
```

- `kestrel-web` and `kestrel-api` are the open-source podinfo image (no app code).
- `redis` is the cache.
- `Vault` (dev mode) holds the API key; `External Secrets` syncs it into the pod.
- Everything is defined as code: OpenTofu for the cluster add-ons, Kustomize for the apps.

## Prerequisites

All free. macOS (or Linux / WSL2).

- [Colima](https://github.com/abiosoft/colima) running with at least 4 CPUs and 6 GB RAM, plus the Docker CLI
- kind, kubectl, helm, opentofu, kustomize:

```bash
brew install kubectl kind helm opentofu kustomize
```

Start Colima if it is not already running:

```bash
colima start --cpu 4 --memory 6
```

If port 80 is already taken on your laptop, free it before `make up` (ingress binds to it).

## Commands

| Command | What it does |
|---|---|
| `make up` | Create the cluster, install add-ons, seed secrets, deploy both environments. Safe to run twice. |
| `make test` | Smoke-test both environments. Exits non-zero on failure. |
| `make down` | Delete the cluster and everything in it. |

```bash
make up
make test
```

## Reach the apps

| Environment | URL |
|---|---|
| Staging | http://web-staging.localtest.me |
| Prod | http://web-prod.localtest.me |

`*.localtest.me` resolves to `127.0.0.1`, so no `/etc/hosts` changes are needed.

## How secrets work

`make up` runs `scripts/seed-vault.sh`, which writes a random `API_KEY` into Vault
for each environment (the values live only in Vault, never in Git). A
`ClusterSecretStore` lets External Secrets read Vault, and one `ExternalSecret`
per environment turns that into a Kubernetes Secret that `kestrel-api` consumes as
`KESTREL_API_KEY`. Staging and prod get different values.

## Repo layout

```
infra/     OpenTofu: namespaces + Helm add-ons (ingress-nginx, Vault, External Secrets)
k8s/       Kustomize: base (web, api, redis) + staging and prod overlays
scripts/   cluster bootstrap, Vault seeding, smoke test
.github/   CI: tofu fmt + validate, kustomize build + kubeconform, trivy config
```

## Clean up

```bash
make down
```
