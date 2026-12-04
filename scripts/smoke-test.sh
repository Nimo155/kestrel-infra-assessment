#!/usr/bin/env bash
set -euo pipefail

# Smoke-tests both environments. Exits non-zero on the first failure.
# Per environment it checks:
#   1. /healthz through the Ingress returns 200
#   2. a Redis round-trip via kestrel-api (POST then GET /cache/{key})
#   3. KESTREL_API_KEY is present in the pod and matches Vault

fail() { echo "FAIL: $*" >&2; exit 1; }

vault_key() {
  kubectl -n platform exec -i vault-0 -- \
    sh -c "VAULT_ADDR=http://127.0.0.1:8200 VAULT_TOKEN=root vault kv get -field=API_KEY secret/kestrel/$1/api"
}

check_env() {
  local env="$1" host="$2" port="$3"
  local ns="kestrel-${env}"
  echo "== ${env} =="

  # 1. /healthz through the Ingress
  local code
  code=$(curl -s -o /dev/null -w "%{http_code}" --max-time 10 "http://${host}/healthz")
  [ "$code" = "200" ] || fail "${env}: /healthz returned ${code}, expected 200"
  echo "  healthz via ingress: 200"

  # 2. Redis round-trip through kestrel-api (POST then GET /cache/{key})
  kubectl -n "$ns" port-forward svc/kestrel-api "${port}:80" >/dev/null 2>&1 &
  local pf=$!
  sleep 2
  local key="smoke-$$" val="val-$$-${RANDOM}" got=""
  curl -s -o /dev/null -XPOST "http://localhost:${port}/cache/${key}" -d "$val"
  local i
  for i in 1 2 3 4 5; do
    got=$(curl -s "http://localhost:${port}/cache/${key}" || true)
    [ "$got" = "$val" ] && break
    sleep 1
  done
  kill "$pf" 2>/dev/null || true
  [ "$got" = "$val" ] || fail "${env}: Redis round-trip mismatch (got '${got}', want '${val}')"
  echo "  redis round-trip: ok"

  # 3. KESTREL_API_KEY present and matches Vault
  local pod_key vault
  pod_key=$(kubectl -n "$ns" exec deploy/kestrel-api -- printenv KESTREL_API_KEY)
  vault=$(vault_key "$env")
  { [ -n "$pod_key" ] && [ "$pod_key" = "$vault" ]; } || fail "${env}: KESTREL_API_KEY missing or does not match Vault"
  echo "  KESTREL_API_KEY: present and matches Vault"
}

check_env staging web-staging.localtest.me 18081
check_env prod    web-prod.localtest.me    18082

# Staging and prod must hold different API keys.
s=$(kubectl -n kestrel-staging exec deploy/kestrel-api -- printenv KESTREL_API_KEY)
p=$(kubectl -n kestrel-prod exec deploy/kestrel-api -- printenv KESTREL_API_KEY)
[ "$s" != "$p" ] || fail "staging and prod have the same KESTREL_API_KEY"
echo "== cross-env =="
echo "  staging and prod keys differ: ok"

echo ""
echo "All smoke tests passed."
