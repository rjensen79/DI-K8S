#!/usr/bin/env bash
# Writes build/override.yaml from helm/override.yaml.tpl. Needs the cluster (reads the worker IP).
# Usage: scripts/render-override.sh [inventory.yaml]
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
INV="${1:-inventory.yaml}"; [ -f "$INV" ] || INV=inventory.example.yaml
inv() { local v; v=$(sed -n -E "s/^$1:[[:space:]]*\"?([^\"#]*)\"?[[:space:]]*(#.*)?$/\1/p" "$INV" | head -1 | sed -E 's/[[:space:]]+$//'); echo "${v:-$2}"; }
HOST=$(inv host "")
if [ -z "$HOST" ]; then
  IP=$(kubectl get nodes -l node-role.kubernetes.io/worker -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
  HOST="di.${IP//./-}.nip.io"
fi
mkdir -p build
sed -e "s|__HOST__|${HOST}|" -e "s|__BRAND__|${DI_BRAND:-ibm}|" helm/override.yaml.tpl > build/override.yaml
echo "Wrote build/override.yaml (host: $HOST)"
