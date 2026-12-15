#!/usr/bin/env bash
# Installs the Helm plugin "di-postrender" (the post-renderer for the DI chart) if it is missing.
# Idempotent. make install, make deploy, and helm/render-check.sh call it.
set -euo pipefail
cd "$(dirname "$0")/.."
helm plugin list | awk 'NR>1{print $1}' | grep -qx di-postrender || helm plugin install helm/di-postrender --verify=false
