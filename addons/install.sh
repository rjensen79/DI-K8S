#!/usr/bin/env bash
# Installs all add-ons for component 02. Idempotent.
# Usage: KUBECONFIG=<file> addons/install.sh
set -euo pipefail
cd "$(dirname "$0")"
./install-base.sh
kubectl apply -f cluster-issuer.yaml
./install-ingress.sh
./install-postgres.sh
