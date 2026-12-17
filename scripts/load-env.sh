#!/usr/bin/env bash
# Source this file to load .env. It reads KEY=VALUE lines literally.
# The shell does not expand $, backticks, or quotes inside values, so passwords with $ work.
# One pair of surrounding single or double quotes is removed. Lines starting with # are ignored.
if [ -n "${1:-}" ]; then _di_env="$1"
elif [ -n "${BASH_SOURCE[0]:-}" ]; then _di_env="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/.env"
else _di_env="$PWD/.env"   # zsh and other shells: run from the repo root
fi
if [ -f "$_di_env" ]; then
  while IFS= read -r _line || [ -n "$_line" ]; do
    _line="${_line%$'\r'}"   # Windows line ends (CRLF)
    case "$_line" in ''|'#'*) continue ;; esac
    _k="${_line%%=*}"; _v="${_line#*=}"
    case "$_k" in *[!A-Za-z0-9_]*|'') continue ;; esac
    case "$_v" in
      \'*\') _v="${_v:1:${#_v}-2}" ;;
      \"*\") _v="${_v:1:${#_v}-2}" ;;
    esac
    export "$_k=$_v"
  done < "$_di_env"
fi
# Repo root = the folder that holds .env (or the repo root when .env is missing)
if [ -n "${BASH_SOURCE[0]:-}" ]; then DI_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"; else DI_ROOT="$PWD"; fi
export DI_ROOT

# Switches: accept True, TRUE, yes, 1, on, and spaces or a "# comment" after the value. Normalize to true or false.
for _b in SINGLE_NODE AE_ENABLED DEMO_DATA_ENABLED DEMO_POLICIES_ENABLED DEMO_SCAN_ENABLED; do
  _v="$(printenv "$_b" || true)"; [ -n "$_v" ] || continue
  _v="${_v%%#*}"; _v="$(printf '%s' "$_v" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')"
  case "$_v" in true|yes|on|1) export "$_b=true" ;; false|no|off|0) export "$_b=false" ;;
    *) echo "WARNING: $_b has the value '$_v' in .env. Use true or false." >&2 ;; esac
done

# Defaults for every setting that is not set in .env. The meaning of each value is in .env-template.
: "${CLUSTER_NAME:=${USER}-di}"
: "${DI_NAMESPACE:=di}"
: "${DI_TENANT_NAME:=default}"
: "${KEYCLOAK_ADMIN_USER:=admin}"
: "${KEYCLOAK_ADMIN_EMAIL:=admin@example.com}"
: "${KEYCLOAK_ADMIN_PASSWORD:=pureuser}"
: "${REGISTRY_SERVER:=repo-docker.1touch.io}"
: "${DI_BRAND:=edi}"
: "${DI_CHART_VERSION:=5.2.0}"
: "${DI_SUBSCRIPTION_TIER=CONTEXT_EDITION}"
: "${DI_SUBSCRIPTION_PLAN=POC}"
: "${AE_ENABLED:=true}"
: "${AE_DEPLOYMENT_NAME:=cluster scanner}"
: "${AE_NAMESPACE:=di-ae}"
: "${DEMO_DATA_ENABLED:=true}"
: "${SINGLE_NODE:=false}"
: "${MASTER_CPU:=4}"
: "${MASTER_MEMORY_GB:=8}"
: "${WORKER_CPU:=8}"
: "${WORKER_MEMORY_GB:=32}"
: "${KUBECONFIG:=$DI_ROOT/cluster/$CLUSTER_NAME.kubeconfig}"
export CLUSTER_NAME DI_NAMESPACE DI_TENANT_NAME KEYCLOAK_ADMIN_USER KEYCLOAK_ADMIN_EMAIL KEYCLOAK_ADMIN_PASSWORD REGISTRY_SERVER \
  DI_BRAND DI_CHART_VERSION DI_SUBSCRIPTION_TIER DI_SUBSCRIPTION_PLAN SINGLE_NODE AE_ENABLED AE_DEPLOYMENT_NAME AE_NAMESPACE DEMO_DATA_ENABLED MASTER_CPU MASTER_MEMORY_GB WORKER_CPU WORKER_MEMORY_GB KUBECONFIG

# di_host: the public host name. DI_HOST from .env, or di.<worker-ip-with-dashes>.nip.io from the cluster.
di_host() {
  if [ -n "${DI_HOST:-}" ]; then echo "$DI_HOST"; return; fi
  local ip
  ip=$(kubectl get nodes -l node-role.kubernetes.io/worker -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')
  echo "di.${ip//./-}.nip.io"
}

unset _di_env _line _k _v _b
