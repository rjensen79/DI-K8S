#!/usr/bin/env bash
# Runs a target of cluster/Makefile with the right settings from .env (cluster name, VM sizes,
# and the px-deploy settings file that holds the vCenter login).
# Usage: scripts/cluster.sh <target> [make args]      Example: scripts/cluster.sh deploy verify
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
export DEFAULTS; DEFAULTS=$(scripts/gen-px-defaults.sh)
exec make -C cluster NAME="$CLUSTER_NAME" CLUSTER_NAME="$CLUSTER_NAME" \
  WORKER_CPU="$WORKER_CPU" WORKER_MEMORY="$WORKER_MEMORY_GB" MASTER_CPU="$MASTER_CPU" MASTER_MEMORY="$MASTER_MEMORY_GB" SINGLE_NODE="$SINGLE_NODE" \
  CREATE_ARGS="${PXD_CREATE_ARGS---ignore_version}" "$@"
