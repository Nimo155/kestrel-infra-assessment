.PHONY: up test down

up:
	@echo "Creating cluster..."
	# tofu apply, cluster setup, secrets, deploy both envs

test:
	@echo "Running smoke tests..."
	# healthz, redis round-trip, KESTREL_API_KEY check

down:
	@echo "Tearing down..."
	kind delete clusters --all
