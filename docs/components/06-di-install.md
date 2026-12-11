# 06 DI install

**Goal:** `make install` deploys DI with one command.

## Tasks
1. Create the namespace.
2. Render `override.yaml` from `inventory.yaml` (host, auth provider, AI flag, secret names, `global.registry`).
3. Run `helm upgrade --install onprem <chart> --version <v> -n <ns> -f override.yaml --post-renderer <script>`. Use `--wait --timeout`.
4. Check the resource quota against the minimum resources in `docs/FINDINGS.md`.
5. Add `scripts/preflight.sh`: node Ready, helm version, DNS for `host`, registry login, StorageClass, ingress, cert-manager, PostgreSQL reachable.

## Done when
All DI pods are Running and Ready.
