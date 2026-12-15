#!/usr/bin/env bash
# Creates every Secret and ConfigMap that the DI chart needs. Idempotent:
# an object that exists is not changed, so passwords and keys stay the same on rerun.
# Usage: scripts/gen-secrets.sh      (settings come from .env)
# Names and keys come from the DI guide summary and the real 5.2.0 chart (templates/_validation.tpl).
# Items marked [VERIFY] are not confirmed. SMK_DB_MASTER_KEYS: format v<N>:<base64> (from the portal error message). Key size 32 bytes is a guess.
set -euo pipefail
cd "$(dirname "$0")/.."
# Credentials come from .env (ignored by Git). See .env-template.
. scripts/load-env.sh
exists() { kubectl -n "$NS" get "$1" "$2" >/dev/null 2>&1; }
# genpw: 20 chars with upper, lower, digit, special (policy: 10-64 chars) [VERIFY]
genpw() { echo "$(openssl rand -base64 24 | tr -d '/+=' | head -c 16)aZ9!"; }

NS="$DI_NAMESPACE"
TENANT_NAME="$DI_TENANT_NAME"
KC_USER="$KEYCLOAK_ADMIN_USER"
KC_EMAIL="$KEYCLOAK_ADMIN_EMAIL"
REG_SERVER="$REGISTRY_SERVER"
REG_USER="${REGISTRY_USER:-}"
REG_PASS="${REGISTRY_PASSWORD:-}"
HOST=$(di_host)

kubectl get ns "$NS" >/dev/null 2>&1 || kubectl create ns "$NS"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT

# --- CA files from cert-manager (our root CA) and CloudNativePG (database CA)
kubectl -n cert-manager get secret di-root-ca -o jsonpath='{.data.tls\.crt}' | base64 -d > "$TMP/root-ca.crt"
kubectl -n "$NS" get secret di-pg-ca -o jsonpath='{.data.ca\.crt}' | base64 -d > "$TMP/pg-ca.crt"

# --- Service CA bundle that the truststore init containers read (replaces OpenShift Service CA)
exists configmap openshift-service-ca.crt || \
  kubectl -n "$NS" create configmap openshift-service-ca.crt --from-file=service-ca.crt="$TMP/root-ca.crt"

# --- Database secrets (from component 03). Secret names are our choice [VERIFY against chart values]
db_secret() { # <name> <db> <user> <password>
  exists secret "$1" || kubectl -n "$NS" create secret generic "$1" \
    --from-literal=host=di-pg-rw."$NS".svc --from-literal=port=5432 --from-literal=dbname="$2" \
    --from-literal=user="$3" --from-literal=password="$4"
}
db_secret portal-db-credentials portal portal \
  "$(kubectl -n "$NS" get secret di-pg-app -o jsonpath='{.data.password}' | base64 -d)"
db_secret keycloak-db-credentials keycloak keycloak \
  "$(kubectl -n "$NS" get secret di-pg-keycloak -o jsonpath='{.data.password}' | base64 -d)"
for n in portal-db-ca keycloak-db-ca; do
  exists secret "$n" || kubectl -n "$NS" create secret generic "$n" --from-file=ca.crt="$TMP/pg-ca.crt"
done

# --- portal-secrets
if ! exists secret portal-secrets; then
  # One password for keystore and truststore: the chart feeds CERT_STORE_PASSWORD (truststore reader in the
  # portal) from TLS_KEYSTORE_PASSWORD. Different passwords give "Failed to load truststore" in the UI.
  TLS_PW=$(genpw)
  openssl genrsa -out "$TMP/token.key" 2048 2>/dev/null
  openssl rsa -in "$TMP/token.key" -pubout -out "$TMP/token.pub" 2>/dev/null
  kubectl -n "$NS" create secret generic portal-secrets \
    --from-file=TOKEN_KEY="$TMP/token.key" --from-file=TOKEN_PUBLIC_KEY="$TMP/token.pub" \
    --from-literal=TLS_KEYSTORE_PASSWORD="$TLS_PW" --from-literal=TLS_TRUSTSTORE_PASSWORD="$TLS_PW" \
    --from-literal=SMK_DB_MASTER_KEYS="v1:$(openssl rand -base64 32)" \
    --from-literal=AGENT_TEMPLATES_DOCKER_REGISTRY="$REG_SERVER" \
    --from-literal=AGENT_TEMPLATES_DOCKER_USERNAME="${REG_USER:-unset}" \
    --from-literal=AGENT_TEMPLATES_DOCKER_PASSWORD="${REG_PASS:-unset}" \
    --from-file=CUSTOM_CA="$TMP/root-ca.crt"
fi

# --- portal-tenants-config. Format read from the portal 1.235.1 image (OnPremCredentialsProvider):
# {"tenants":[{"id","user","db_name","password"}]}. The id is UUIDv5(OID namespace, db_name) without
# dashes (same as: uuidgen --sha1 -n @oid -N <db_name> | tr -d '-').
if ! exists secret portal-tenants-config; then
  PORTAL_PW=$(kubectl -n "$NS" get secret portal-db-credentials -o jsonpath='{.data.password}' | base64 -d)
  TENANT_ID=$(python3 -c 'import uuid,sys; print(uuid.uuid5(uuid.NAMESPACE_OID, sys.argv[1]).hex)' portal)
  jq -n --arg id "$TENANT_ID" --arg pw "$PORTAL_PW" \
    '{tenants:[{id:$id,user:"portal",db_name:"portal",password:$pw}]}' > "$TMP/tenants.json"
  kubectl -n "$NS" create secret generic portal-tenants-config \
    --from-file=tenants.json="$TMP/tenants.json" --from-literal=DB_SSL=true \
    --from-literal=DB_HOST=di-pg-rw."$NS".svc --from-literal=DB_PORT=5432 --from-literal=DB_NAME=portal \
    --from-literal=DB_USER=portal --from-literal=DB_PASSWORD="$PORTAL_PW"
fi

# --- Keycloak admin secrets
for n in keycloak-master-admin keycloak-realm-admin; do
  exists secret "$n" || kubectl -n "$NS" create secret generic "$n" \
    --from-literal=username="$KC_USER" --from-literal=password="$KEYCLOAK_ADMIN_PASSWORD" --from-literal=email="$KC_EMAIL"
done

# --- Image pull secret: only when registry credentials exist
if [ -n "$REG_USER" ] && [ -n "$REG_PASS" ]; then
  exists secret onprem-image-pull || kubectl -n "$NS" create secret docker-registry onprem-image-pull \
    --docker-server="$REG_SERVER" --docker-username="$REG_USER" --docker-password="$REG_PASS"
else
  echo "NOTE: REGISTRY_USER or REGISTRY_PASSWORD is empty in .env. Skipped onprem-image-pull."
fi

echo "Host: $HOST   Namespace: $NS"
kubectl -n "$NS" get secret,configmap | grep -v -E "^secret/di-pg|kube-root-ca"
