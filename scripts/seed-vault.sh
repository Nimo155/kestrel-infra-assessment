#!/usr/bin/env bash
set -euo pipefail

# Writes a random API key into Vault for each environment, and gives External
# Secrets a token to read Vault. Values are generated here and only ever live in
# Vault, never in Git. Safe to run twice: existing keys are left untouched.

VAULT_NS="platform"
VAULT_POD="vault-0"
ESO_NS="external-secrets"
VAULT_TOKEN="root" # dev-mode root token; this is a throwaway dev Vault only

# Run a vault command inside the Vault pod (no vault CLI needed on the laptop).
vault_exec() {
  kubectl -n "$VAULT_NS" exec -i "$VAULT_POD" -- \
    sh -c "VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=$VAULT_TOKEN $*"
}

# Write a random API_KEY for one environment, only if it is not already set.
seed_env() {
  local env="$1"
  local path="secret/kestrel/${env}/api"
  if vault_exec "vault kv get $path" >/dev/null 2>&1; then
    echo "Vault: $path already set, leaving it unchanged."
  else
    local key="${env}-$(openssl rand -hex 12)"
    vault_exec "vault kv put $path API_KEY=$key" >/dev/null
    echo "Vault: wrote a new API_KEY for '$env'."
  fi
}

seed_env staging
seed_env prod

# Give External Secrets a token to authenticate to Vault. Created at run time,
# never committed. Apply is idempotent.
kubectl -n "$ESO_NS" create secret generic vault-token \
  --from-literal=token="$VAULT_TOKEN" \
  --dry-run=client -o yaml | kubectl apply -f - >/dev/null
echo "External Secrets: vault-token ensured in namespace '$ESO_NS'."
