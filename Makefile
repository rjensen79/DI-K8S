# Targets for DI-K8S. Set KUBECONFIG to the cluster kubeconfig.
.PHONY: addons
addons: ## Install storage, cert-manager, metrics-server, CA issuer, ingress
	addons/install.sh

.PHONY: secrets
secrets: ## Create DI secrets and ConfigMaps (idempotent)
	scripts/gen-secrets.sh

.PHONY: chart-check
chart-check: ## Check chart + post-renderer on the cluster. Real: CHART="build/chart/onprem-openshift -f build/override.yaml" DRY_RUN_SERVER=1
	helm/render-check.sh $(CHART)

.PHONY: chart override
chart: ## Pull the DI chart into build/chart (needs .env)
	scripts/pull-chart.sh
override: ## Write build/override.yaml from helm/override.yaml.tpl
	scripts/render-override.sh

.PHONY: install
install: ## Install or upgrade DI (needs addons, secrets, chart, override)
	@. scripts/load-env.sh; DI_NAMESPACE=$${DI_NAMESPACE:-di} helm upgrade --install onprem build/chart/onprem-openshift \
	  -n $${DI_NAMESPACE:-di} -f build/override.yaml --post-renderer di-postrender --wait --timeout 10m

.PHONY: verify
verify: ## Smoke tests: pods, certificates, HTTPS, Keycloak login (PKCE), portal API with token
	scripts/verify.sh

.PHONY: deploy delete overview rebuild
deploy: ## Build the whole environment (cluster, add-ons, DI, tests) and print the overview table
	scripts/deploy.sh
delete: ## DESTROY the whole environment (cluster VMs in vCenter). Asks for the cluster name. YES=1 skips the question
	scripts/delete.sh
overview: ## Print URLs, user names, and passwords of all services
	scripts/overview.sh
rebuild: ## Delete (no question) and build again from zero
	scripts/rebuild.sh --delete

.PHONY: backup
backup: ## Dump the DI databases to build/backups/ and test the restore (temporary databases)
	scripts/backup-db.sh --test-restore
