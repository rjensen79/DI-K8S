#!/usr/bin/env bash
# Installs the CloudNativePG operator and the DI PostgreSQL cluster. Idempotent.
# Usage: KUBECONFIG=<file> addons/install-postgres.sh
set -euo pipefail
cd "$(dirname "$0")"
if [ -f ../.env ]; then set -a; . ../.env; set +a; fi
source versions.env

helm repo add cnpg https://cloudnative-pg.github.io/charts --force-update >/dev/null
helm upgrade --install cnpg cnpg/cloudnative-pg --version "$CNPG_CHART" -n cnpg-system --create-namespace --wait

kubectl get ns di >/dev/null 2>&1 || kubectl create ns di
# Keep the existing password when the Secret exists.
if ! kubectl -n di get secret di-pg-keycloak >/dev/null 2>&1; then
  kubectl -n di create secret generic di-pg-keycloak --type=kubernetes.io/basic-auth \
    --from-literal=username=keycloak --from-literal=password="$(openssl rand -base64 24 | tr -d '/+=')"
fi
sed "s|POSTGRES_IMAGE|${POSTGRES_IMAGE}|" postgres.yaml | kubectl apply -f -
kubectl -n di wait cluster/di-pg --for=condition=Ready --timeout=600s
