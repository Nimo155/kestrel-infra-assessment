# Kestrel Platform - Local Setup

A local copy of the Kestrel platform running on Kubernetes. Brings up staging and prod environments with one command.

## Prerequisites

- macOS (Apple Silicon or Intel)
- [Colima](https://github.com/abiosoft/colima) running with at least 4 CPUs and 6 GB RAM
- Docker CLI
- kind, kubectl, helm, opentofu, kustomize. Install with:

```bash
brew install kubectl kind helm opentofu kustomize
```

Start Colima if it isn't running:

```bash
colima start --cpu 4 --memory 6
```

## Bring it up

```bash
make up
```

This creates the kind cluster, installs add-ons (ingress, Vault, External Secrets), seeds secrets, and deploys both environments.

## Reach the apps

| Environment | URL |
|---|---|
| Staging | http://web-staging.localtest.me |
| Prod | http://web-prod.localtest.me |

> `*.localtest.me` resolves to `127.0.0.1`, so no `/etc/hosts` changes are needed.

## Smoke test

```bash
make test
```

Checks both environments: `/healthz` through ingress, Redis round-trip, and the expected `KESTREL_API_KEY`.

## Tear it down

```bash
make down
```

Deletes the kind cluster and everything it created.
