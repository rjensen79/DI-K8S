#!/usr/bin/env bash
# Installs local-path storage, cert-manager, and metrics-server. Idempotent.
# Usage: KUBECONFIG=<file> addons/install-base.sh
set -euo pipefail
cd "$(dirname "$0")"
if [ -f ../.env ]; then set -a; . ../.env; set +a; fi
source versions.env

kubectl apply -f "https://raw.githubusercontent.com/rancher/local-path-provisioner/${LOCAL_PATH_VERSION}/deploy/local-path-storage.yaml"
kubectl patch storageclass local-path -p '{"metadata":{"annotations":{"storageclass.kubernetes.io/is-default-class":"true"}}}'

helm repo add jetstack https://charts.jetstack.io --force-update >/dev/null
helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/ --force-update >/dev/null
helm repo update >/dev/null

helm upgrade --install cert-manager jetstack/cert-manager --version "$CERT_MANAGER_CHART" \
  -n cert-manager --create-namespace --set crds.enabled=true --wait
helm upgrade --install metrics-server metrics-server/metrics-server --version "$METRICS_SERVER_CHART" \
  -n kube-system -f metrics-server-values.yaml --wait
