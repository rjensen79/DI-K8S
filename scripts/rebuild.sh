#!/usr/bin/env bash
# Builds everything from zero: cluster, add-ons, PostgreSQL, secrets, DI, smoke tests.
# Usage: scripts/rebuild.sh [--delete]     --delete first destroys the existing cluster (shared vCenter!)
# Settings (.env): K8S_SIMPLE_DIR, CLUSTER_NAME, KUBECONFIG, registry values, DI_BRAND, DI_CHART_VERSION.
# Prints the time of each phase. Stops at the first error.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
K8S_SIMPLE_DIR="${K8S_SIMPLE_DIR:-$HOME/Git/k8s-simple}"
CLUSTER_NAME="${CLUSTER_NAME:-${USER}-di}"
export KUBECONFIG="${KUBECONFIG:-$K8S_SIMPLE_DIR/$CLUSTER_NAME.kubeconfig}"

T0=$(date +%s); TL=$T0; declare -a TIMES
phase() { local now; now=$(date +%s); [ -n "${CUR:-}" ] && TIMES+=("$(printf '%-34s %4ds' "$CUR" $((now-TL)))"); TL=$now; CUR="$1"; echo; echo "=== $1  ($(date +%H:%M:%S))"; }

if [ "${1:-}" = "--delete" ]; then
  phase "1a Delete cluster $CLUSTER_NAME"
  make -C "$K8S_SIMPLE_DIR" delete NAME="$CLUSTER_NAME"
fi
phase "1b Create cluster (k8s-simple)"
make -C "$K8S_SIMPLE_DIR" deploy verify NAME="$CLUSTER_NAME" CREATE_ARGS=--ignore_version
phase "2 Add-ons and PostgreSQL";   addons/install.sh
phase "3 Secrets";                  scripts/gen-secrets.sh
phase "4 Chart and override";       scripts/pull-chart.sh; scripts/render-override.sh
phase "5 Install DI"
DI_NAMESPACE="${DI_NAMESPACE:-di}" helm upgrade --install onprem build/chart/onprem-openshift -n "${DI_NAMESPACE:-di}" \
  -f build/override.yaml --post-renderer di-postrender --wait --timeout 10m
phase "6 Smoke tests";              scripts/verify.sh
phase "done"
echo; echo "=== Time per phase"; printf '%s\n' "${TIMES[@]}"; echo "TOTAL: $(( $(date +%s) - T0 ))s"
