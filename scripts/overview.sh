#!/usr/bin/env bash
# Prints an overview of every service you can open: URL, user name, and password.
# The passwords come from the cluster secrets. They go to the terminal only, never to a file.
# Usage: scripts/overview.sh      (reads .env for KUBECONFIG)
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
NS="$DI_NAMESPACE"
sec() { kubectl -n "$NS" get secret "$1" -o jsonpath="{.data.$2}" | base64 -d; }

export DI_HOST; DI_HOST=$(kubectl -n "$NS" get ingress frontend -o jsonpath='{.spec.rules[0].host}')
export DI_RP DI_RU DI_MP DI_MU DI_PP DI_KP
DI_RU=$(sec keycloak-realm-admin username);  DI_RP=$(sec keycloak-realm-admin password)
DI_MU=$(sec keycloak-master-admin username); DI_MP=$(sec keycloak-master-admin password)
DI_PP=$(sec di-pg-app password);             DI_KP=$(sec di-pg-keycloak password)
# Optional demo endpoints (make demo-data). Rows appear only when they exist.
export DI_DEMO_PG_USER="" DI_DEMO_PG_PASS="" DI_DEMO_SMB_USER="" DI_DEMO_SMB_PASS=""
if kubectl -n demo-data get deploy demo-smb >/dev/null 2>&1; then DI_DEMO_SMB_USER=pureuser; DI_DEMO_SMB_PASS=pureuser; fi
if kubectl -n demo-data get secret demo-pg-app >/dev/null 2>&1; then
  DI_DEMO_PG_USER=$(kubectl -n demo-data get secret demo-pg-app -o jsonpath='{.data.username}' | base64 -d)
  DI_DEMO_PG_PASS=$(kubectl -n demo-data get secret demo-pg-app -o jsonpath='{.data.password}' | base64 -d)
fi
export DI_AE=""
if [ "$AE_ENABLED" = true ] && kubectl get ns "$AE_NAMESPACE" >/dev/null 2>&1; then DI_AE="$AE_DEPLOYMENT_NAME (namespace $AE_NAMESPACE: cp, scanner)"; fi
export DI_KUBECONFIG="$KUBECONFIG" DI_CLUSTER="$CLUSTER_NAME" DI_ROOT="$DI_ROOT" DI_NS="$NS"
export DI_MASTER_IP; DI_MASTER_IP=$(kubectl get nodes -l node-role.kubernetes.io/control-plane -o jsonpath='{.items[0].status.addresses[?(@.type=="InternalIP")].address}')

python3 -I - <<'PY'
import os
e = os.environ
h = e["DI_HOST"]
rows = [
    ("DI UI (realm onprem)",          f"https://{h}/",                                       e["DI_RU"], e["DI_RP"]),
    ("Keycloak account (realm onprem)", f"https://{h}/keycloak/realms/onprem/account/",      e["DI_RU"], e["DI_RP"]),
    ("Keycloak admin console (master)", f"https://{h}/keycloak/admin/master/console/",       e["DI_MU"], e["DI_MP"]),
]
if e["DI_DEMO_SMB_USER"]:
    for sh, risk in (("share", ""), ("public", " (sensitivity low)"), ("projects", " (sensitivity high)"), ("backup", " (sensitivity critical)")):
        rows.append((f"Demo SMB share {sh}{risk} (fake data)", r"\\demo-smb.demo-data.svc.cluster.local" + "\\" + sh, e["DI_DEMO_SMB_USER"], e["DI_DEMO_SMB_PASS"]))
if e["DI_DEMO_PG_USER"]:
    rows.append(("Demo PostgreSQL (fake data, for DI scans)", "demo-pg-rw.demo-data.svc.cluster.local:5432/demo", e["DI_DEMO_PG_USER"], e["DI_DEMO_PG_PASS"]))
if e["DI_AE"]:
    rows.append(("Analytic Engine", e["DI_AE"], "-", "-"))
head = ("Service", "URL", "Username", "Password")
w = [max(len(r[i]) for r in [head] + rows) for i in range(4)]
line = "+" + "+".join("-" * (x + 2) for x in w) + "+"
fmt = lambda r: "| " + " | ".join(r[i].ljust(w[i]) for i in range(4)) + " |"
print("\n" + "=" * len(line))
print(" DI environment overview")
print("=" * len(line))
print(line); print(fmt(head)); print(line)
for r in rows: print(fmt(r))
print(line)
print(f"""
 Browser: the certificate comes from our own CA, so the browser shows a warning.
   To trust it: kubectl get secret -n cert-manager di-root-ca -o jsonpath='{{.data.tls\\.crt}}' | base64 -d > di-root-ca.crt

 Not exposed outside the cluster (use kubectl):
   PostgreSQL   kubectl -n {e["DI_NS"]} port-forward svc/di-pg-rw 5432:5432      (sslmode=verify-full needs the CA: secret di-pg-ca)
                database portal   user portal    password {e["DI_PP"]}
                database keycloak user keycloak  password {e["DI_KP"]}

 Cluster:
   kubeconfig   {e["DI_KUBECONFIG"]}
   kubectl      kubectl --kubeconfig {e["DI_KUBECONFIG"]} get pods -n {e["DI_NS"]}
   master SSH   make ssh     (master {e["DI_MASTER_IP"]}, run in {e["DI_ROOT"]})
""")
PY
