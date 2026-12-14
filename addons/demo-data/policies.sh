#!/usr/bin/env bash
# Creates the demo policies in DI through the portal API (policies.py) and activates the prebuilt ones. Idempotent.
# It needs DI. If DI is missing, it prints a note and exits 0. Set DEMO_POLICIES_ENABLED=false in .env to skip.
# Usage: addons/demo-data/policies.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/../../scripts/load-env.sh"
[ "${DEMO_POLICIES_ENABLED:-true}" = true ] || { echo "Demo policies skipped (DEMO_POLICIES_ENABLED=false)."; exit 0; }
kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin >/dev/null 2>&1 || { echo "Demo policies not made: DI is not installed."; exit 0; }
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
kubectl -n cert-manager get secret di-root-ca -o jsonpath='{.data.tls\.crt}' | base64 -d > "$TMP/ca.crt"
DI_USER=$(kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin -o jsonpath='{.data.username}' | base64 -d)
export DI_PASSWORD=$(kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin -o jsonpath='{.data.password}' | base64 -d)
python3 -I "$here/policies.py" "$(di_host)" "$DI_USER" "$TMP/ca.crt"
