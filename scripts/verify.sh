#!/usr/bin/env bash
# Smoke tests for the DI install. Read-only. Exit code 0 = all checks passed.
# Usage: scripts/verify.sh [namespace]      (reads .env for KUBECONFIG)
set -uo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
NS="${1:-${DI_NAMESPACE:-di}}"
FAIL=0
pass() { printf '  PASS  %s\n' "$1"; }
fail() { printf '  FAIL  %s\n' "$1"; FAIL=1; }
check() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then pass "$name"; else fail "$name"; fi; }

TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
HOST=$(kubectl -n "$NS" get ingress frontend -o jsonpath='{.spec.rules[0].host}' 2>/dev/null)
echo "Host: ${HOST:-<none>}   Namespace: $NS"
[ -n "$HOST" ] || { fail "Ingress frontend has a host"; exit 1; }
kubectl get secret -n cert-manager di-root-ca -o jsonpath='{.data.tls\.crt}' | base64 -d > "$TMP/ca.crt"

echo "== Cluster"
NOTREADY=$(kubectl get nodes --no-headers | awk '$2!="Ready"' | wc -l | tr -d ' ')
[ "$NOTREADY" = 0 ] && pass "All nodes Ready" || fail "$NOTREADY node(s) not Ready"
check "PostgreSQL cluster di-pg is healthy" kubectl -n "$NS" wait cluster/di-pg --for=condition=Ready --timeout=20s
check "Default StorageClass exists" bash -c "kubectl get sc | grep -q '(default)'"

echo "== DI workloads"
for d in frontend portal keycloak; do
  check "Deployment $d available" kubectl -n "$NS" wait deploy/$d --for=condition=Available --timeout=20s
done
BAD=$(kubectl -n "$NS" get pods --no-headers | grep -v -E "^di-pg" | awk '{split($2,a,"/"); if ($3!="Running" || a[1]!=a[2]) print $1}')
[ -z "$BAD" ] && pass "All DI pods Running and Ready" || fail "Pods not ready: $BAD"
check "Certificates Ready" bash -c "! kubectl -n $NS get certificate --no-headers | awk '\$2!=\"True\"' | grep -q ."
ADDR=$(kubectl -n "$NS" get ingress frontend -o jsonpath='{.status.loadBalancer.ingress[0].ip}')
[ -n "$ADDR" ] && pass "Ingress has an address ($ADDR)" || fail "Ingress has no address"
RESTARTS=$(kubectl -n "$NS" get pods --no-headers | grep -v -E "^di-pg" | awk '{s+=$4} END{print s+0}')
[ "$RESTARTS" -le 2 ] && pass "Restarts so far: $RESTARTS" || fail "Too many restarts: $RESTARTS"

echo "== HTTP(S) from this machine"
code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 "http://$HOST/")
[ "$code" = 301 ] && pass "HTTP redirects to HTTPS [$code]" || fail "HTTP did not redirect [$code]"
code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 --cacert "$TMP/ca.crt" "https://$HOST/")
[ "$code" = 200 ] && pass "Frontend over HTTPS, certificate verified with our CA [$code]" || fail "Frontend HTTPS [$code]"
ISS=$(curl -s --max-time 15 --cacert "$TMP/ca.crt" "https://$HOST/keycloak/realms/onprem/.well-known/openid-configuration" | jq -r .issuer 2>/dev/null)
[ "$ISS" = "https://$HOST/keycloak/realms/onprem" ] && pass "Keycloak issuer matches the public URL" || fail "Keycloak issuer is '$ISS'"
code=$(curl -s -o /dev/null -w '%{http_code}' --max-time 15 --cacert "$TMP/ca.crt" "https://$HOST/api/actuator/health")
[ "$code" = 401 ] && pass "Portal API needs a token [$code]" || fail "Portal API without token [$code]"
HEALTH=$(kubectl -n "$NS" exec deploy/portal -c portal -- wget -q -O- --no-check-certificate https://localhost:8083/actuator/health 2>/dev/null | jq -r .status 2>/dev/null)
[ "$HEALTH" = UP ] && pass "Portal /actuator/health is UP (inside the pod)" || fail "Portal health is '$HEALTH'"

echo "== Login (Keycloak, PKCE)"
PW=$(kubectl -n "$NS" get secret keycloak-realm-admin -o jsonpath='{.data.password}' | base64 -d)
USERNAME=$(kubectl -n "$NS" get secret keycloak-realm-admin -o jsonpath='{.data.username}' | base64 -d)
DI_TEST_PASSWORD="$PW" python3 -I scripts/login-test.py "$HOST" "$USERNAME" "$TMP/ca.crt" || FAIL=1

if [ "$AE_ENABLED" = true ] && kubectl get ns "$AE_NAMESPACE" >/dev/null 2>&1; then
  echo "== Analytic Engine ($AE_DEPLOYMENT_NAME)"
  for d in cp scanner; do
    check "Deployment $d available ($AE_NAMESPACE)" kubectl -n "$AE_NAMESPACE" wait deploy/$d --for=condition=Available --timeout=20s
  done
  AE_ST=$(DI_PASSWORD="$PW" helm/di-postrender/.venv/bin/python -I addons/analytic-engine/status.py "$HOST" "$USERNAME" "$TMP/ca.crt" "$AE_DEPLOYMENT_NAME" 2>&1 | tail -1)
  [ "$AE_ST" = ONLINE ] && pass "Portal shows deployment '$AE_DEPLOYMENT_NAME' ONLINE" || fail "Portal shows deployment '$AE_DEPLOYMENT_NAME' as '$AE_ST'"
fi

echo; [ "$FAIL" = 0 ] && echo "ALL CHECKS PASSED" || echo "SOME CHECKS FAILED"
exit "$FAIL"
