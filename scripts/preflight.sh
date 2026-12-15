#!/usr/bin/env bash
# Checks that this machine and your .env are ready for "make deploy". Read-only. Exit code 0 = ready.
# Usage: scripts/preflight.sh
set -uo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
FAIL=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n        -> %s\n' "$1" "$2"; FAIL=1; }
warn() { printf '  WARN  %s\n' "$1"; }

echo "== Tools on this machine"
for t in make docker kubectl helm jq python3 openssl curl; do
  command -v "$t" >/dev/null 2>&1 && pass "$t found" || fail "$t not found" "install it (macOS: brew bundle, or make tools)"
done
if command -v helm >/dev/null 2>&1; then
  hv=$(helm version --template '{{.Version}}' 2>/dev/null | sed 's/^v//')
  [ "${hv%%.*}" -ge 4 ] 2>/dev/null && pass "Helm $hv (4 or newer)" || fail "Helm is '$hv', the chart needs Helm 4" "brew upgrade helm (or: brew bundle)"
fi
if command -v python3 >/dev/null 2>&1; then
  python3 -c 'import sys; sys.exit(sys.version_info < (3, 9))' 2>/dev/null \
    && pass "Python $(python3 -c 'import platform; print(platform.python_version())') (3.9 or newer)" \
    || fail "Python is older than 3.9" "install Python 3.9 or newer"
  _vt=$(mktemp -d); python3 -m venv "$_vt/v" >/dev/null 2>&1 && [ -x "$_vt/v/bin/pip" ] \
    && pass "Python venv and pip work" \
    || fail "python3 -m venv does not work (or pip is missing)" "Debian/Ubuntu: sudo apt install python3-venv python3-pip"
  rm -rf "$_vt"
fi
if command -v docker >/dev/null 2>&1; then
  docker info >/dev/null 2>&1 && pass "Docker is running" || fail "Docker is not running" "start Docker Desktop (or the Docker service)"
  docker image inspect px-deploy >/dev/null 2>&1 && pass "Docker image 'px-deploy' found" \
    || fail "Docker image 'px-deploy' not found" "install px-deploy: curl https://raw.githubusercontent.com/PureStorage-OpenConnect/px-deploy/master/install.sh | bash"
fi
[ -f "$HOME/.px-deploy/defaults.yml" ] && pass "~/.px-deploy/defaults.yml found (made by the px-deploy installer)" \
  || fail "~/.px-deploy/defaults.yml not found" "run the px-deploy installer (README, step 2)"

echo "== .env"
[ -f .env ] && pass ".env exists" || { fail ".env does not exist" "cp .env-template .env, then fill it in (README, step 4)"; echo; echo "NOT READY"; exit 1; }
for v in VSPHERE_HOST VSPHERE_USER VSPHERE_PASSWORD VSPHERE_DATACENTER VSPHERE_COMPUTE_RESOURCE VSPHERE_RESOURCE_POOL \
         VSPHERE_DATASTORE VSPHERE_NETWORK VSPHERE_TEMPLATE REGISTRY_USER REGISTRY_PASSWORD; do
  val="${!v:-}"
  if [ -z "$val" ]; then fail "$v is empty" "set it in .env (see .env-template)"
  elif [[ "$val" == *YOUR_* || "$val" == *CHANGE_ME* || "$val" == *example.com* ]]; then fail "$v still has the placeholder value" "set the real value in .env"
  else pass "$v is set"; fi
done
case "$CLUSTER_NAME" in *[!a-z0-9-]*|'') fail "CLUSTER_NAME '$CLUSTER_NAME' has bad characters" "use lower-case letters, digits, and dashes";; *) pass "CLUSTER_NAME is $CLUSTER_NAME";; esac
[ ${#CLUSTER_NAME} -le 40 ] || warn "CLUSTER_NAME is long; VM names get longer than 63 characters?"

if [ "${1:-}" != "--no-network" ] && [ "$FAIL" = 0 ]; then
  echo "== Network"
  code=$(curl -sk -o /dev/null -w '%{http_code}' --max-time 15 "https://$VSPHERE_HOST/" 2>/dev/null || true)
  [ "$code" != 000 ] && [ -n "$code" ] && pass "vCenter $VSPHERE_HOST answers on HTTPS [$code]" \
    || fail "vCenter $VSPHERE_HOST does not answer on port 443" "check VSPHERE_HOST, your VPN, and the firewall"
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 -u "$REGISTRY_USER:$REGISTRY_PASSWORD" "https://$REGISTRY_SERVER/v2/" 2>/dev/null || true)
  [ "$code" = 200 ] && pass "Registry login works ($REGISTRY_SERVER)" \
    || fail "Registry login failed [$code]" "check REGISTRY_USER and REGISTRY_PASSWORD in .env (401 = wrong credentials)"
  if [ "$code" = 200 ]; then
    tags=$(curl -s --max-time 20 -u "$REGISTRY_USER:$REGISTRY_PASSWORD" "https://$REGISTRY_SERVER/v2/v5/$DI_BRAND/helm/onprem-openshift/tags/list" | jq -r '.tags[]?' 2>/dev/null)
    echo "$tags" | grep -qx "$DI_CHART_VERSION" && pass "Chart v5/$DI_BRAND/helm/onprem-openshift:$DI_CHART_VERSION exists" \
      || fail "Chart version $DI_CHART_VERSION not found for brand '$DI_BRAND'" "check DI_BRAND and DI_CHART_VERSION in .env (your account may not see this brand)"
  fi
fi
echo; [ "$FAIL" = 0 ] && echo "READY: run make deploy" || echo "NOT READY: fix the FAIL lines above"
exit "$FAIL"
