#!/usr/bin/env bash
# Registers the demo PostgreSQL and SMB share in DI through the portal API: credential "pureuser" and the datasource. Idempotent.
# It needs DI (make install) and the Analytic Engine (make ae). If one is missing, it prints a note and exits 0.
# Usage: addons/demo-data/register-di.sh
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/../../scripts/load-env.sh"

skip() { echo "Not registered in DI: $1"; exit 0; }
kubectl -n demo-data get secret demo-pg-app >/dev/null 2>&1 || skip "demo PostgreSQL is not installed."
kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin >/dev/null 2>&1 || skip "DI is not installed."
[ "$AE_ENABLED" = true ] || skip "AE_ENABLED=false. A datasource needs a scanner (Analytic Engine)."

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
venv="$DI_ROOT/helm/di-postrender/.venv"
if [ ! -x "$venv/bin/python" ]; then python3 -m venv "$venv"; fi
"$venv/bin/python" -c "import cryptography, yaml" 2>/dev/null || "$venv/bin/pip" install -q -r "$DI_ROOT/helm/di-postrender/requirements.txt"

kubectl -n cert-manager get secret di-root-ca -o jsonpath='{.data.tls\.crt}' | base64 -d > "$TMP/ca.crt"
DI_USER=$(kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin -o jsonpath='{.data.username}' | base64 -d)
export DI_PASSWORD=$(kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin -o jsonpath='{.data.password}' | base64 -d)
export DEMO_PG_USER=$(kubectl -n demo-data get secret demo-pg-app -o jsonpath='{.data.username}' | base64 -d)
export DEMO_PG_PASSWORD=$(kubectl -n demo-data get secret demo-pg-app -o jsonpath='{.data.password}' | base64 -d)

"$venv/bin/python" -I "$here/register-di.py" "$(di_host)" "$DI_USER" "$TMP/ca.crt" "$AE_DEPLOYMENT_NAME" \
  demo-pg-rw.demo-data.svc.cluster.local 5432 demo "$DEMO_PG_USER" \
  $(kubectl -n demo-data get deploy demo-smb >/dev/null 2>&1 && echo demo-smb.demo-data.svc.cluster.local 445 share,public,projects,backup)
