#!/usr/bin/env bash
# Destroys the whole environment: the cluster VMs in the shared vCenter (and with them DI and the data).
# Asks you to type the cluster name. Use YES=1 to skip the question (for scripts).
# Usage: scripts/delete.sh
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
K8S_SIMPLE_DIR="${K8S_SIMPLE_DIR:-$HOME/Git/k8s-simple}"; CLUSTER_NAME="${CLUSTER_NAME:-${USER}-di}"
if [ "${YES:-}" != 1 ]; then
  echo "This destroys the cluster '$CLUSTER_NAME' (VMs in vCenter), DI, and all its data."
  printf "Type the cluster name to confirm: "; read -r answer || answer=""
  [ "$answer" = "$CLUSTER_NAME" ] || { echo "Cancelled. Nothing was deleted."; exit 1; }
fi
make -C "$K8S_SIMPLE_DIR" delete NAME="$CLUSTER_NAME"
echo "Deleted $CLUSTER_NAME."
