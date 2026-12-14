#!/usr/bin/env bash
# Deploys all demo data endpoints: every folder here that has an install.sh. Idempotent.
# Each folder is one endpoint for DI scans (now: postgres, smb). To add one, make <name>/install.sh
# that is idempotent, uses its own namespace (demo-<name> or demo-data), and prints how to connect.
# At the end it registers the PostgreSQL and the SMB share in DI (register-di.sh).
# Usage: KUBECONFIG=<file> addons/demo-data/install.sh [name ...]     (default: all)
set -euo pipefail
cd "$(dirname "$0")"
names=("$@")
[ ${#names[@]} -gt 0 ] || for d in */install.sh; do names+=("${d%/install.sh}"); done
for n in "${names[@]}"; do
  [ -x "$n/install.sh" ] || { echo "Unknown demo endpoint: $n" >&2; exit 1; }
  echo "=== demo-data: $n"
  "./$n/install.sh"
done
# Register the endpoints in DI (credential + datasource, through the portal API). Skips with a note if DI or the scanner is missing.
echo "=== demo-data: register in DI"
./register-di.sh

# Demo policies that match the data (policies.sh). They need DI; a skip is not an error.
echo "=== demo-data: policies in DI"
./policies.sh

# Scan the demo datasources, so risk, sensitivity, and policy hits are there (scan.sh).
echo "=== demo-data: scan in DI"
./scan.sh
