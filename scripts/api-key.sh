#!/usr/bin/env bash
# Makes a DI API key (role DC_API) through the portal API and writes an MCP client config for it.
# Files (mode 600, ignored by git): build/di-api-key, build/mcp.json, build/di-root-ca.crt, .mcp.json, .claude/settings.local.json.
# Idempotent. Usage: scripts/api-key.sh        (settings: API_KEY_NAME, API_KEY_DAYS in .env)
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
OUT="$DI_ROOT/build"; mkdir -p "$OUT"
kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin >/dev/null 2>&1 || { echo "DI is not installed. Skipping the API key."; exit 0; }

venv="$DI_ROOT/helm/di-postrender/.venv"
[ -x "$venv/bin/python" ] || python3 -m venv "$venv"
"$venv/bin/python" -c "import cryptography, yaml" 2>/dev/null || "$venv/bin/pip" install -q -r "$DI_ROOT/helm/di-postrender/requirements.txt"

kubectl -n cert-manager get secret di-root-ca -o jsonpath='{.data.tls\.crt}' | base64 -d > "$OUT/di-root-ca.crt"
DI_USER=$(kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin -o jsonpath='{.data.username}' | base64 -d)
export DI_PASSWORD; DI_PASSWORD=$(kubectl -n "$DI_NAMESPACE" get secret keycloak-realm-admin -o jsonpath='{.data.password}' | base64 -d)
"$venv/bin/python" -I scripts/api-key.py "$(di_host)" "$DI_USER" "$OUT/di-root-ca.crt" "${API_KEY_NAME:-di-k8s-mcp}" "${API_KEY_DAYS:-90}" "$OUT"

# Project files: Claude Code started in the repo folder finds the MCP server by itself. Git ignores both files.
install -m 600 "$OUT/mcp.json" "$DI_ROOT/.mcp.json"
mkdir -p "$DI_ROOT/.claude"
printf '{\n  "env": { "NODE_EXTRA_CA_CERTS": "%s" },\n  "enableAllProjectMcpServers": true\n}\n' "$OUT/di-root-ca.crt" > "$DI_ROOT/.claude/settings.local.json"
chmod 600 "$DI_ROOT/.claude/settings.local.json"
cat <<MSG
MCP config: $DI_ROOT/.mcp.json (copy: $OUT/mcp.json)
Start Claude Code in $DI_ROOT. The server "di" is ready (check with /mcp).
MSG
