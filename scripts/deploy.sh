#!/usr/bin/env bash
# Builds the whole environment: cluster, add-ons, PostgreSQL, secrets, DI, Analytic Engine, demo data (PostgreSQL, SMB), API key + MCP config, smoke tests, overview.
# Safe to run again: an existing cluster is kept, and every step is idempotent.
# All settings come from .env (see .env-template).
# Usage: scripts/deploy.sh
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh

T0=$(date +%s); TL=$T0; declare -a TIMES; CUR=""
phase() { local now; now=$(date +%s); [ -n "$CUR" ] && TIMES+=("$(printf '%-34s %4ds' "$CUR" $((now-TL)))"); TL=$now; CUR="$1"; echo; echo "=== $1  ($(date +%H:%M:%S))"; }

phase "0 Preflight checks"
scripts/preflight.sh

phase "1 Cluster $CLUSTER_NAME"
if kubectl get nodes --request-timeout=15s >/dev/null 2>&1; then
  echo "Cluster already exists and answers. Skipping creation."
elif [ -f "$HOME/.px-deploy/deployments/$CLUSTER_NAME.yml" ]; then
  echo "px-deploy knows the deployment $CLUSTER_NAME, but its kubeconfig is missing. Fetching it."
  scripts/cluster.sh kubeconfig verify
else
  scripts/cluster.sh deploy verify
fi

phase "2 Add-ons and PostgreSQL";   addons/install.sh
phase "3 Secrets";                  scripts/gen-secrets.sh
phase "4 Chart and override";       scripts/pull-chart.sh; scripts/render-override.sh
phase "5 Install DI"
scripts/install-plugin.sh
# A weak admin password breaks the realm import of Keycloak 26.8. Then the post-renderer removes the policy.
RP="$KEYCLOAK_ADMIN_PASSWORD"
if [[ ${#RP} -ge 10 && $RP =~ [A-Z] && $RP =~ [a-z] && $RP =~ [0-9] && $RP =~ [^A-Za-z0-9] ]]; then
  export DI_RELAX_PASSWORD_POLICY=0
else
  export DI_RELAX_PASSWORD_POLICY=1
fi
if ! helm upgrade --install onprem build/chart/onprem-openshift -n "$DI_NAMESPACE" \
  -f build/override.yaml --post-renderer di-postrender --wait --timeout 10m; then
  echo; echo "ERROR: the DI install failed. Collecting diagnostics."
  scripts/diagnose.sh "$DI_NAMESPACE" || true
  exit 1
fi
scripts/keycloak-admin.sh
if [ "$AE_ENABLED" = true ]; then
  phase "6 Analytic Engine ($AE_DEPLOYMENT_NAME)"; addons/analytic-engine/install.sh
fi
if [ "$DEMO_DATA_ENABLED" = true ]; then
  phase "7 Demo data (PostgreSQL, 4 SMB shares, DI datasources, policies, scans)"; addons/demo-data/install.sh
fi
phase "8 API key and MCP config";    scripts/api-key.sh
phase "9 Smoke tests";              scripts/verify.sh
phase "done"
echo; echo "=== Time per phase"; printf '%s\n' "${TIMES[@]}"; echo "TOTAL: $(( $(date +%s) - T0 ))s"
scripts/overview.sh
