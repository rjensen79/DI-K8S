#!/usr/bin/env bash
# Builds everything from zero. With --delete it first destroys the existing cluster (no question asked).
# Usage: scripts/rebuild.sh [--delete]
set -euo pipefail
cd "$(dirname "$0")/.."
[ "${1:-}" = "--delete" ] && YES=1 scripts/delete.sh
exec scripts/deploy.sh
