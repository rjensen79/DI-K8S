#!/usr/bin/env bash
# Writes build/override.yaml from helm/override.yaml.tpl. Needs the cluster (reads the worker IP).
# Usage: scripts/render-override.sh      (settings come from .env)
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
HOST=$(di_host)
mkdir -p build
sed -e "s|__HOST__|${HOST}|" -e "s|__BRAND__|${DI_BRAND}|" helm/override.yaml.tpl > build/override.yaml
echo "Wrote build/override.yaml (host: $HOST)"
