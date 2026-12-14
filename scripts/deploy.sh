#!/usr/bin/env bash
# Builds the whole environment: cluster, add-ons, PostgreSQL, secrets, DI, smoke tests, overview.
# Safe to run again: an existing cluster is kept, and every step is idempotent.
# Settings (.env): K8S_SIMPLE_DIR, CLUSTER_NAME, KUBECONFIG, registry values, DI_BRAND, DI_CHART_VERSION.
# Usage: scripts/deploy.sh
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
K8S_SIMPLE_DIR="${K8S_SIMPLE_DIR:-$HOME/Git/k8s-simple}"
CLUSTER_NAME="${CLUSTER_NAME:-${USER}-di}"
NS="${DI_NAMESPACE:-di}"
export KUBECONFIG="${KUBECONFIG:-$K8S_SIMPLE_DIR/$CLUSTER_NAME.kubeconfig}" DI_NAMESPACE="$NS"

T0=$(date +%s); TL=$T0; declare -a TIMES; CUR=""
phase() { local now; now=$(date +%s); [ -n "$CUR" ] && TIMES+=("$(printf '%-34s %4ds' "$CUR" $((now-TL)))"); TL=$now; CUR="$1"; echo; echo "=== $1  ($(date +%H:%M:%S))"; }

phase "1 Cluster $CLUSTER_NAME"
if kubectl get nodes --request-timeout=15s >/dev/null 2>&1; then
  echo "Cluster already exists and answers. Skipping creation."
else
  make -C "$K8S_SIMPLE_DIR" deploy verify NAME="$CLUSTER_NAME" CREATE_ARGS=--ignore_version
fi
phase "2 Add-ons and PostgreSQL";   addons/install.sh
phase "3 Secrets";                  scripts/gen-secrets.sh
phase "4 Chart and override";       scripts/pull-chart.sh; scripts/render-override.sh
phase "5 Install DI"
helm upgrade --install onprem build/chart/onprem-openshift -n "$NS" \
  -f build/override.yaml --post-renderer di-postrender --wait --timeout 10m
phase "6 Smoke tests";              scripts/verify.sh
phase "done"
echo; echo "=== Time per phase"; printf '%s\n' "${TIMES[@]}"; echo "TOTAL: $(( $(date +%s) - T0 ))s"
scripts/overview.sh
