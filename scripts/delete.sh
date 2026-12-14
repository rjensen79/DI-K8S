#!/usr/bin/env bash
# Destroys the whole environment: the cluster VMs in vCenter (and with them DI and all its data).
# Asks you to type the cluster name. Use YES=1 to skip the question (for scripts).
# Usage: scripts/delete.sh
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
if [ "${YES:-}" != 1 ]; then
  echo "This destroys the cluster '$CLUSTER_NAME' (VMs in vCenter ${VSPHERE_HOST:-?}), DI, and all its data."
  printf "Type the cluster name to confirm: "; read -r answer || answer=""
  [ "$answer" = "$CLUSTER_NAME" ] || { echo "Cancelled. Nothing was deleted."; exit 1; }
fi
scripts/cluster.sh delete
echo "Deleted $CLUSTER_NAME."
