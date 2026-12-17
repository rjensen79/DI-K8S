#!/usr/bin/env bash
# Checks that this machine and your .env are ready for "make deploy". Read-only. Exit code 0 = ready.
# Usage: scripts/preflight.sh
set -uo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
FAIL=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n        -> %s\n' "$1" "$2"; FAIL=1; }
warn() { printf '  WARN  %s\n' "$1"; WARNS=$((WARNS+1)); }
info() { printf '        %s\n' "$1"; }
WARNS=0

echo "== Tools on this machine"
for t in make docker kubectl helm jq python3 openssl curl ssh base64; do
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

echo "== Sizing and resources"
# DI needs 1.6 CPU / 1.7 Gi. With PostgreSQL, Analytic Engine, demo data, and add-ons the worker needs about 6 CPU / 20 GB.
num() { case "$2" in ''|*[!0-9]*) fail "$1 is '$2', not a number" "set a whole number in .env";; *) return 0;; esac; return 1; }
if num WORKER_CPU "$WORKER_CPU" && num WORKER_MEMORY_GB "$WORKER_MEMORY_GB" && num MASTER_CPU "$MASTER_CPU" && num MASTER_MEMORY_GB "$MASTER_MEMORY_GB"; then
  if [ "$WORKER_CPU" -lt 4 ] || [ "$WORKER_MEMORY_GB" -lt 16 ]; then
    fail "Worker is too small: $WORKER_CPU vCPU / $WORKER_MEMORY_GB GB" "use at least 4 vCPU and 16 GB (WORKER_CPU, WORKER_MEMORY_GB). Recommended: 8 vCPU / 32 GB"
  elif [ "$WORKER_CPU" -lt 8 ] || [ "$WORKER_MEMORY_GB" -lt 32 ]; then
    warn "Worker is small: $WORKER_CPU vCPU / $WORKER_MEMORY_GB GB (recommended 8 / 32)"
    info "DI can start, but Keycloak may be slow or get OOMKilled when the Analytic Engine and the demo data run too."
  else pass "Worker size $WORKER_CPU vCPU / $WORKER_MEMORY_GB GB"; fi
  if [ "$SINGLE_NODE" = true ]; then
    info "SINGLE_NODE=true: one VM with $WORKER_CPU vCPU / $WORKER_MEMORY_GB GB runs the control plane and DI (MASTER_* is not used)."
  elif [ "$MASTER_CPU" -lt 2 ] || [ "$MASTER_MEMORY_GB" -lt 4 ]; then
    fail "Master is too small: $MASTER_CPU vCPU / $MASTER_MEMORY_GB GB" "kubeadm needs at least 2 vCPU. Use 4 vCPU / 8 GB (MASTER_CPU, MASTER_MEMORY_GB)"
  elif [ "$MASTER_CPU" -lt 4 ] || [ "$MASTER_MEMORY_GB" -lt 8 ]; then
    warn "Master is small: $MASTER_CPU vCPU / $MASTER_MEMORY_GB GB (recommended 4 / 8)"
  else pass "Master size $MASTER_CPU vCPU / $MASTER_MEMORY_GB GB"; fi
fi
free_kb=$(df -k "$HOME" 2>/dev/null | awk 'NR==2{print $4}')
if [ -n "$free_kb" ]; then
  free_gb=$((free_kb/1024/1024))
  if [ "$free_gb" -lt 5 ]; then fail "Only $free_gb GB free on this machine ($HOME)" "free at least 10 GB (Docker image, Helm charts, build/ folder)"
  elif [ "$free_gb" -lt 10 ]; then warn "Only $free_gb GB free on this machine ($HOME)"
  else pass "$free_gb GB free on this machine"; fi
fi
if kubectl get nodes --request-timeout=10s >/dev/null 2>&1; then
  # A cluster already answers: check what it really has.
  wcpu=$(kubectl get nodes -l node-role.kubernetes.io/worker -o jsonpath='{.items[0].status.allocatable.cpu}' 2>/dev/null)
  wmem=$(kubectl get nodes -l node-role.kubernetes.io/worker -o jsonpath='{.items[0].status.allocatable.memory}' 2>/dev/null)
  if [ -n "$wcpu" ] && [ -n "$wmem" ]; then
    wmem_gb=$(( ${wmem%Ki} / 1024 / 1024 ))
    if [ "$wcpu" -lt 6 ] 2>/dev/null || [ "$wmem_gb" -lt 20 ]; then
      warn "The existing worker has $wcpu CPU / $wmem_gb GB allocatable (needs about 6 / 20)"
      info "make deploy keeps an existing cluster. To resize, run make delete, change .env, and run make deploy."
    else pass "Existing worker: $wcpu CPU / $wmem_gb GB allocatable"; fi
  fi
  info "A cluster already answers (KUBECONFIG=$KUBECONFIG). make deploy keeps it and continues."
fi

if [ "${1:-}" != "--no-network" ] && [ "$FAIL" = 0 ]; then
  echo "== Network"
  code=$(curl -sk -o /dev/null -w '%{http_code}' --max-time 15 "https://$VSPHERE_HOST/" 2>/dev/null || true)
  [ "$code" != 000 ] && [ -n "$code" ] && pass "vCenter $VSPHERE_HOST answers on HTTPS [$code]" \
    || fail "vCenter $VSPHERE_HOST does not answer on port 443" "check VSPHERE_HOST, your VPN, and the firewall"
  # vCenter login and objects (REST API, read-only)
  tok=$(curl -sk --max-time 20 -X POST -u "$VSPHERE_USER:$VSPHERE_PASSWORD" "https://$VSPHERE_HOST/api/session" | tr -d '"')
  if [ -z "$tok" ] || [ "${#tok}" -lt 10 ] || [[ "$tok" == *"{"* ]]; then
    fail "vCenter login failed for $VSPHERE_USER" "check VSPHERE_USER and VSPHERE_PASSWORD in .env (domain form: user@vsphere.local)"
  else
    pass "vCenter login works ($VSPHERE_USER)"
    vc() { curl -sk --max-time 20 -H "vmware-api-session-id: $tok" "https://$VSPHERE_HOST/api/vcenter/$1"; }
    enc() { jq -rn --arg v "$1" '$v|@uri'; }
    chk() { # kind, label, value: warn when the object is not found by name
      local n; [ -n "$3" ] || return 0
      n=$(vc "$1?names=$(enc "${3##*/}")" | jq 'length' 2>/dev/null)
      if [ "${n:-0}" -ge 1 ] 2>/dev/null; then pass "vCenter $2 '${3##*/}' exists"
      else warn "vCenter $2 '${3##*/}' not found by name"; info "check $4 in .env. A wrong value stops the cluster build (step 1)."; fi
    }
    chk datacenter datacenter "$VSPHERE_DATACENTER" VSPHERE_DATACENTER
    chk datastore datastore "$VSPHERE_DATASTORE" VSPHERE_DATASTORE
    chk network network "$VSPHERE_NETWORK" VSPHERE_NETWORK
    chk resource-pool "resource pool" "$VSPHERE_RESOURCE_POOL" VSPHERE_RESOURCE_POOL
    ds=$(vc "datastore?names=$(enc "${VSPHERE_DATASTORE##*/}")" | jq -r '.[0] | "\(.free_space // 0) \(.capacity // 0)"' 2>/dev/null)
    if [ -n "$ds" ] && [ "${ds%% *}" -gt 0 ] 2>/dev/null; then
      dfree=$(( ${ds%% *} / 1073741824 ))
      if [ "$dfree" -lt 100 ]; then fail "Datastore has only $dfree GB free" "the 2 VMs and their disks need about 100 GB. Use another datastore (VSPHERE_DATASTORE)"
      elif [ "$dfree" -lt 200 ]; then warn "Datastore has $dfree GB free (VM disks and local-path volumes need about 100 GB or more)"
      else pass "Datastore has $dfree GB free"; fi
    fi
    curl -sk -o /dev/null -X DELETE -H "vmware-api-session-id: $tok" "https://$VSPHERE_HOST/api/session"
  fi
  # Download sources used by the add-ons (an air-gapped or proxied network blocks them)
  for u in https://charts.jetstack.io https://traefik.github.io/charts https://cloudnative-pg.github.io/charts \
           https://kubernetes-sigs.github.io/metrics-server https://raw.githubusercontent.com https://ghcr.io https://quay.io https://registry.k8s.io; do
    code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "$u/" 2>/dev/null || true)
    [ -n "$code" ] && [ "$code" != 000 ] && pass "Internet: $u answers [$code]" \
      || fail "Internet: $u does not answer" "this machine and the cluster VMs need this site (proxy, firewall, DNS?)"
  done
  code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 20 -u "$REGISTRY_USER:$REGISTRY_PASSWORD" "https://$REGISTRY_SERVER/v2/" 2>/dev/null || true)
  [ "$code" = 200 ] && pass "Registry login works ($REGISTRY_SERVER)" \
    || fail "Registry login failed [$code]" "check REGISTRY_USER and REGISTRY_PASSWORD in .env (401 = wrong credentials)"
  if [ "$code" = 200 ]; then
    tags=$(curl -s --max-time 20 -u "$REGISTRY_USER:$REGISTRY_PASSWORD" "https://$REGISTRY_SERVER/v2/v5/$DI_BRAND/helm/onprem-openshift/tags/list" | jq -r '.tags[]?' 2>/dev/null)
    echo "$tags" | grep -qx "$DI_CHART_VERSION" && pass "Chart v5/$DI_BRAND/helm/onprem-openshift:$DI_CHART_VERSION exists" \
      || fail "Chart version $DI_CHART_VERSION not found for brand '$DI_BRAND'" "check DI_BRAND and DI_CHART_VERSION in .env (your account may not see this brand)"
  fi
fi
echo
if [ "$FAIL" != 0 ]; then echo "NOT READY: fix the FAIL lines above"
elif [ "$WARNS" != 0 ]; then echo "READY WITH $WARNS WARNING(S): read the WARN lines above. make deploy can run, but it may be slow or fail."
else echo "READY: run make deploy"; fi
exit "$FAIL"
