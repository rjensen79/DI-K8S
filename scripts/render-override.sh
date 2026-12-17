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

# Subscription tier and plan: the portal turns on File Intelligence and related features from these two env vars.
if [ -n "$DI_SUBSCRIPTION_TIER" ]; then
  cat >> build/override.yaml <<EOF
    extraEnvVars:
      - name: EDI_SUBSCRIPTION_TIER
        value: "${DI_SUBSCRIPTION_TIER}"
      - name: EDI_SUBSCRIPTION_PLAN
        value: "${DI_SUBSCRIPTION_PLAN}"
EOF
  echo "Subscription: $DI_SUBSCRIPTION_TIER / $DI_SUBSCRIPTION_PLAN"
fi
