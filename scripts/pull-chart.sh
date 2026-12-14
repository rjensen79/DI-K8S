#!/usr/bin/env bash
# Pulls the DI chart into build/chart/ using .env (DI_BRAND, DI_CHART_VERSION, registry login).
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
: "${DI_BRAND:?set DI_BRAND in .env}"; : "${DI_CHART_VERSION:?set DI_CHART_VERSION in .env}"
printf %s "${REGISTRY_PASSWORD:?set REGISTRY_PASSWORD in .env}" | \
  helm registry login "${REGISTRY_SERVER:-repo-docker.1touch.io}" -u "${REGISTRY_USER:?set REGISTRY_USER in .env}" --password-stdin >/dev/null
rm -rf build/chart; mkdir -p build/chart
helm pull "oci://${REGISTRY_SERVER:-repo-docker.1touch.io}/v5/${DI_BRAND}/helm/onprem-openshift" --version "$DI_CHART_VERSION" --untar --untardir build/chart
echo "Chart in build/chart/onprem-openshift"
