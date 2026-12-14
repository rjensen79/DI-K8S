#!/usr/bin/env bash
# Renders the chart, runs the post-renderer, and validates the result on the cluster.
# Usage: helm/render-check.sh [chart-dir-or-oci-ref] [extra helm args...]
# Default chart: the mock chart. Reads .env (KUBECONFIG).
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
CHART="${1:-mock-chart/onprem-openshift}"; shift || true
NS="${DI_NAMESPACE:-di}"; export DI_NAMESPACE="$NS"
helm plugin list | grep -q "^di-postrender" || helm plugin install helm/di-postrender --verify=false
OUT=$(mktemp); trap 'rm -f "$OUT"' EXIT

echo "== helm template (raw): OpenShift-only kinds"
helm template onprem "$CHART" -n "$NS" "$@" | grep -E "^(kind|apiVersion): .*(Route|openshift.io)" | sort | uniq -c || true
helm template onprem "$CHART" -n "$NS" "$@" ${DRY_RUN_SERVER:+--dry-run=server} --post-renderer di-postrender > "$OUT"

echo "== after post-render: kinds"
grep -E "^kind:" "$OUT" | sort | uniq -c
if grep -E "openshift\.io" "$OUT" >/dev/null; then echo "FAIL: openshift.io still in output"; grep -n "openshift\.io" "$OUT"; exit 1; fi

echo "== kubectl apply --dry-run=server"
kubectl apply -n "$NS" --dry-run=server -f "$OUT"
