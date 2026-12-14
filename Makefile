# Targets for DI-K8S. Set KUBECONFIG to the cluster kubeconfig.
.PHONY: addons
addons: ## Install storage, cert-manager, metrics-server, CA issuer, ingress
	addons/install.sh

.PHONY: secrets
secrets: ## Create DI secrets and ConfigMaps (idempotent)
	scripts/gen-secrets.sh
