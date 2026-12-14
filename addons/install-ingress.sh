#!/usr/bin/env bash
# Installs Traefik on the worker host network. Idempotent.
# Usage: KUBECONFIG=<file> addons/install-ingress.sh
set -euo pipefail
cd "$(dirname "$0")"
if [ -f ../.env ]; then set -a; . ../.env; set +a; fi
source versions.env
NODE_IP=$(kubectl get nodes -l node-role.kubernetes.io/worker -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
helm repo add traefik https://traefik.github.io/charts --force-update >/dev/null
sed "s/INGRESS_NODE_IP/${NODE_IP}/" traefik-values.yaml | \
  helm upgrade --install traefik traefik/traefik --version "$TRAEFIK_CHART" -n traefik --create-namespace -f - --wait --timeout 5m
echo "Ingress IP: ${NODE_IP}  (DNS name: <name>.${NODE_IP//./-}.nip.io)"
