#!/usr/bin/env bash
# Scans all demo datasources in DI (scan.py): STATISTIC (schema refresh) and then STANDARD_SCAN. Idempotent (it scans again on each run).
# Needs DI and the Analytic Engine. A skip is not an error. Set DEMO_SCAN_ENABLED=false in .env to skip. DEMO_SCAN_TIMEOUT (s) per round, default 900.
# Usage: addons/demo-data/scan.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/../../scripts/load-env.sh"
[ "${DEMO_SCAN_ENABLED:-true}" = true ] || { echo "Demo scan skipped (DEMO_SCAN_ENABLED=false)."; exit 0; }
[ "$AE_ENABLED" = true ] || { echo "Demo scan skipped: AE_ENABLED=false."; exit 0; }
kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin >/dev/null 2>&1 || { echo "Demo scan skipped: DI is not installed."; exit 0; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
kubectl -n cert-manager get secret di-root-ca -o jsonpath='{.data.tls\.crt}' | base64 -d > "$TMP/ca.crt"
DI_USER=$(kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin -o jsonpath='{.data.username}' | base64 -d)
export DI_PASSWORD=$(kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin -o jsonpath='{.data.password}' | base64 -d)
python3 -I "$here/scan.py" "$(di_host)" "$DI_USER" "$TMP/ca.crt"
