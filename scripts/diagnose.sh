#!/usr/bin/env bash
# Prints the facts that explain a failed or stuck install: pods, why each pod is not ready, previous logs, events, node load.
# Read-only. It is called by make deploy and make install when the Helm install fails. You can also run it by hand.
# Usage: scripts/diagnose.sh [namespace]    (default: DI_NAMESPACE)
set -uo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
NS="${1:-$DI_NAMESPACE}"
hr() { printf '\n----- %s\n' "$1"; }

echo; echo "=================== DIAGNOSTICS for namespace $NS ==================="
hr "Pods"
kubectl -n "$NS" get pods -o wide 2>&1
hr "Nodes (load and allocatable)"
kubectl top nodes 2>&1 | head -5
kubectl get nodes -o custom-columns='NAME:.metadata.name,CPU:.status.allocatable.cpu,MEMORY:.status.allocatable.memory' 2>&1

# Pods that are not Ready
bad=$(kubectl -n "$NS" get pods --no-headers 2>/dev/null | awk '{split($2,a,"/"); if (a[1]!=a[2] || ($3!="Running" && $3!="Completed")) print $1}')
HINTS=()
for p in $bad; do
  hr "Pod $p: state"
  kubectl -n "$NS" get pod "$p" -o jsonpath='{range .status.containerStatuses[*]}{.name}{"  restarts="}{.restartCount}{"  state="}{.state}{"\n  last="}{.lastState}{"\n"}{end}' 2>&1
  reason=$(kubectl -n "$NS" get pod "$p" -o jsonpath='{.status.containerStatuses[*].lastState.terminated.reason}' 2>/dev/null)
  waiting=$(kubectl -n "$NS" get pod "$p" -o jsonpath='{.status.containerStatuses[*].state.waiting.reason}' 2>/dev/null)
  hr "Pod $p: events"
  kubectl -n "$NS" get events --field-selector "involvedObject.name=$p" --sort-by=.lastTimestamp 2>/dev/null | tail -8
  hr "Pod $p: log of the previous run (last 40 lines)"
  kubectl -n "$NS" logs "$p" --all-containers --previous --tail=40 2>&1 | tail -40
  hr "Pod $p: log of the current run (last 20 lines)"
  kubectl -n "$NS" logs "$p" --all-containers --tail=20 2>&1 | tail -20
  case "$reason" in *OOMKilled*) HINTS+=("$p was OOMKilled. The worker has too little memory. Raise WORKER_MEMORY_GB in .env, or stop other pods on the node.");; esac
  case "$waiting" in
    ImagePullBackOff|ErrImagePull) HINTS+=("$p cannot pull its image. Check REGISTRY_USER and REGISTRY_PASSWORD in .env and the network to $REGISTRY_SERVER.");;
  esac
  if kubectl -n "$NS" get events --field-selector "involvedObject.name=$p" 2>/dev/null | grep -q "Startup probe failed\|Liveness probe failed"; then
    HINTS+=("$p failed its probe. If the log shows no error, the environment is slow (CPU or disk). Run again, or give the node more CPU.")
  fi
  if kubectl -n "$NS" get events --field-selector "involvedObject.name=$p" 2>/dev/null | grep -q "FailedScheduling"; then
    HINTS+=("$p cannot be scheduled. The node has not enough free CPU or memory. Check the Nodes table above.")
  fi
done
hr "Warning events in the namespace (last 15)"
kubectl -n "$NS" get events --field-selector type=Warning --sort-by=.lastTimestamp 2>&1 | tail -15
hr "PostgreSQL cluster"
kubectl -n "$NS" get cluster.postgresql.cnpg.io 2>&1 | head -5

echo; echo "=================== WHAT TO DO ==================="
if [ ${#HINTS[@]} -gt 0 ]; then printf ' * %s\n' "${HINTS[@]}"
elif [ -z "$bad" ]; then echo " * All pods are ready now. If the install failed, the cause was a timeout. Run make deploy again."
else echo " * No known cause found. Read the logs above. A database error means: check the PostgreSQL pod and the Secrets from step 3."; fi
echo " * make deploy is safe to run again. It continues where it stopped."
echo " * For a support request, send the output of this script: scripts/diagnose.sh $NS"
