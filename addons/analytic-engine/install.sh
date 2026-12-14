#!/usr/bin/env bash
# Install the DI Analytic Engine (Native, self-managed) in Kubernetes from the downloaded template.
# Usage: addons/analytic-engine/install.sh [template: docker-compose.yml, a folder, or a .zip]
#        addons/analytic-engine/install.sh --delete
# Without a template argument, the script gets it from the portal API (login as the Keycloak realm admin),
# like the UI button Deployments -> Add Deployment -> Save -> Actions -> Download Template.
# It uses the deployment AE_DEPLOYMENT_NAME (default "cluster scanner") and creates it if it does not exist.
# Settings in .env (optional): AE_DEPLOYMENT_NAME, AE_REGION (default EU), AE_COUNTRY (default Denmark), AE_NAMESPACE.
# The registration tokens in the template work once and for a short time. After the first start, the refresh
# tokens are kept in PVCs. If the tokens expired before the first start, download the template again.
set -euo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
. "$here/../../scripts/load-env.sh"
NS="$AE_NAMESPACE"

if [ "${1:-}" = "--delete" ]; then
  kubectl delete ns "$NS" --ignore-not-found
  exit 0
fi
SRC="${1:-}"
# Idempotent: a new template makes new tokens. Do nothing if both engines run. AE_FORCE=1 installs again.
if [ -z "$SRC" ] && [ "${AE_FORCE:-}" != 1 ] && kubectl -n "$NS" wait deploy/cp deploy/scanner --for=condition=Available --timeout=5s >/dev/null 2>&1; then
  echo "Analytic Engine already runs in namespace $NS. Nothing to do (AE_FORCE=1 makes a new template and installs again)."
  exit 0
fi
[ -n "${REGISTRY_USER:-}" ] && [ -n "${REGISTRY_PASSWORD:-}" ] || { echo "Set REGISTRY_USER and REGISTRY_PASSWORD in .env" >&2; exit 1; }

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
venv="$DI_ROOT/helm/di-postrender/.venv"
if [ ! -x "$venv/bin/python" ]; then
  python3 -m venv "$venv"; "$venv/bin/pip" install -q -r "$DI_ROOT/helm/di-postrender/requirements.txt"
fi
if [ -z "$SRC" ]; then
  kubectl -n cert-manager get secret di-root-ca -o jsonpath='{.data.tls\.crt}' | base64 -d > "$TMP/ca.crt"
  DI_PASSWORD=$(kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin -o jsonpath='{.data.password}' | base64 -d)
  DI_USER=$(kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin -o jsonpath='{.data.username}' | base64 -d)
  export DI_PASSWORD
  "$venv/bin/python" -I "$here/fetch-template.py" "$(di_host)" "$DI_USER" "$TMP/ca.crt" \
    "$AE_DEPLOYMENT_NAME" "${AE_REGION:-EU}" "${AE_COUNTRY:-Denmark}" "$TMP/docker-compose.yml"
  SRC="$TMP/docker-compose.yml"
fi
case "$SRC" in
  *.zip) unzip -q "$SRC" -d "$TMP/src"; SRC="$TMP/src" ;;
esac
if [ -d "$SRC" ]; then
  SRC=$(find "$SRC" -type f \( -name 'docker-compose.y*ml' -o -name 'compose.y*ml' \) | head -1)
  [ -n "$SRC" ] || { echo "No docker-compose file in the template" >&2; exit 1; }
fi
[ -f "$SRC" ] || { echo "Template not found: $SRC" >&2; exit 1; }

OUT="$DI_ROOT/build/analytic-engine"; mkdir -p "$OUT"
"$venv/bin/python" -I "$here/convert.py" "$SRC" "$NS" > "$OUT/manifests.yaml"   # contains tokens: build/ is ignored by git
chmod 600 "$OUT/manifests.yaml"

kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"
kubectl -n "$NS" create secret docker-registry ae-registry --docker-server="$REGISTRY_SERVER" \
  --docker-username="$REGISTRY_USER" --docker-password="$REGISTRY_PASSWORD" \
  --dry-run=client -o yaml | kubectl apply -f -
kubectl apply -f "$OUT/manifests.yaml"
for d in $(kubectl -n "$NS" get deploy -o name); do kubectl -n "$NS" rollout status "$d" --timeout=600s; done
kubectl -n "$NS" get pods
echo "Check the deployment status in the DI UI (Deployments). It must change from Offline to Online."
