# Local Kestrel platform: bring it up, test it, tear it down with one command each.
CLUSTER_NAME ?= kestrel

.PHONY: up down test cluster infra secrets deploy

# Bring up cluster, add-ons, secrets, and both environments. Safe to run twice.
up: deploy
	@echo "Platform is up."
	@echo "  staging: http://web-staging.localtest.me"
	@echo "  prod:    http://web-prod.localtest.me"
	@echo "Run 'make test' to smoke-test both environments."

# Create the kind cluster if it does not already exist.
cluster:
	@./scripts/create-cluster.sh

# Namespaces and Helm add-ons (ingress-nginx, Vault, External Secrets) via OpenTofu.
infra: cluster
	@cd infra && tofu init -input=false >/dev/null && tofu apply -auto-approve

# Seed Vault with per-environment API keys and apply the ClusterSecretStore.
secrets: infra
	@./scripts/seed-vault.sh
	@kubectl apply -f k8s/external-secrets/clustersecretstore.yaml

# Deploy staging and prod, then wait for them to be ready.
deploy: secrets
	@kubectl apply -k k8s/overlays/staging
	@kubectl apply -k k8s/overlays/prod
	@for ns in kestrel-staging kestrel-prod; do \
		kubectl -n $$ns wait --for=condition=Ready externalsecret/kestrel-api-secrets --timeout=120s; \
		kubectl -n $$ns rollout status deploy/redis --timeout=120s; \
		kubectl -n $$ns rollout status deploy/kestrel-api --timeout=120s; \
		kubectl -n $$ns rollout status deploy/kestrel-web --timeout=120s; \
	done

# Smoke-test both environments. Exits non-zero on any failure.
test:
	@./scripts/smoke-test.sh

# Delete the cluster and the local OpenTofu state it created.
down:
	@kind delete cluster --name $(CLUSTER_NAME)
	@rm -rf infra/terraform.tfstate infra/terraform.tfstate.backup infra/.terraform
