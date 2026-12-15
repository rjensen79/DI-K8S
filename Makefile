# DI on vanilla Kubernetes (vSphere). All settings are in .env (copy .env-template to .env).
# Run "make help" for the list of targets. The usual order: make preflight, make deploy.

.DEFAULT_GOAL := help
.PHONY: help tools preflight deploy delete overview verify rebuild backup ssh addons secrets chart override install chart-check demo-data demo-data-delete ae ae-delete api-key

help: ## Show this help
	@echo "Usage: make <target>"; echo
	@awk -F':.*## ' '/^[a-zA-Z_-]+:.*## / {printf "  %-12s %s\n", $$1, $$2}' $(MAKEFILE_LIST)

tools: ## Install the tools on this Mac with Homebrew (Brewfile)
	brew bundle --file=Brewfile

preflight: ## Check tools, .env, vCenter, and registry access (read-only)
	scripts/preflight.sh
deploy: ## Build the whole environment (cluster, add-ons, DI, tests) and print the overview table
	scripts/deploy.sh
delete: ## DESTROY the whole environment (cluster VMs in vCenter). Asks for the cluster name. YES=1 skips the question
	scripts/delete.sh
overview: ## Print URLs, user names, and passwords of all services
	scripts/overview.sh
verify: ## Smoke tests: pods, certificates, HTTPS, Keycloak login (PKCE), portal API with token
	scripts/verify.sh
rebuild: ## Delete (no question) and build again from zero
	scripts/rebuild.sh --delete
backup: ## Dump the DI databases to build/backups/ and test the restore (temporary databases)
	scripts/backup-db.sh --test-restore
ssh: ## SSH to the master node
	scripts/cluster.sh connect

demo-data: ## Demo endpoints with fake data for DI scans (PostgreSQL + SMB share, pureuser / pureuser), registered in DI. Part of deploy. ONLY=<name> for one
	@. scripts/load-env.sh; addons/demo-data/install.sh $(ONLY)
demo-data-delete: ## Remove all demo endpoints (namespace demo-data)
	@. scripts/load-env.sh; kubectl delete ns demo-data --ignore-not-found

api-key: ## Make a DI API key (role DC_API) and the MCP client config build/mcp.json. Part of deploy
	@. scripts/load-env.sh; scripts/api-key.sh
ae: ## Optional: install the Analytic Engine in Kubernetes (gets the template from the portal API). TEMPLATE=<file> to use a downloaded one
	@. scripts/load-env.sh; addons/analytic-engine/install.sh $(TEMPLATE)
ae-delete: ## Remove the Analytic Engine (namespace di-ae)
	@. scripts/load-env.sh; addons/analytic-engine/install.sh --delete

# Single steps (deploy runs all of them in this order)
addons: ## Step 2: storage, cert-manager, metrics-server, CA issuer, ingress, PostgreSQL
	addons/install.sh
secrets: ## Step 3: create the DI secrets and ConfigMaps (idempotent)
	scripts/gen-secrets.sh
chart: ## Step 4a: pull the DI chart into build/chart
	scripts/pull-chart.sh
override: ## Step 4b: write build/override.yaml from helm/override.yaml.tpl
	scripts/render-override.sh
install: ## Step 5: install or upgrade DI
	@scripts/install-plugin.sh
	@. scripts/load-env.sh; helm upgrade --install onprem build/chart/onprem-openshift -n $$DI_NAMESPACE \
	  -f build/override.yaml --post-renderer di-postrender --wait --timeout 10m \
	  || { scripts/diagnose.sh $$DI_NAMESPACE; exit 1; }
chart-check: ## Check chart + post-renderer on the cluster. CHART=<dir> (default: the mock chart)
	helm/render-check.sh $(CHART)
