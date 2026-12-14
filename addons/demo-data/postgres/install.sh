#!/usr/bin/env bash
# Installs the demo database (PostgreSQL with fake data) in namespace demo-data. Idempotent.
# It needs the CloudNativePG operator (made by install-postgres.sh).
# Usage: KUBECONFIG=<file> addons/demo-data/postgres/install.sh        (remove: kubectl delete ns demo-data)
set -euo pipefail
cd "$(dirname "$0")"
. ../../../scripts/load-env.sh
source ../../versions.env
NS=demo-data

kubectl get crd clusters.postgresql.cnpg.io >/dev/null 2>&1 || { echo "CloudNativePG is missing. Run addons/install-postgres.sh first." >&2; exit 1; }

sed "s|POSTGRES_IMAGE|${POSTGRES_IMAGE}|" demo-db.yaml | kubectl apply -f -
kubectl -n $NS wait cluster/demo-pg --for=condition=Ready --timeout=600s

# Seed: a Job runs psql with the SQL from a ConfigMap. The SQL skips itself when the data exists.
kubectl -n $NS create configmap demo-seed --from-file=seed.sql=seed.sql --from-file=seed-extra.sql=seed-extra.sql --dry-run=client -o yaml | kubectl apply -f -
kubectl -n $NS delete job demo-seed --ignore-not-found --wait
kubectl apply -f - <<YAML
apiVersion: batch/v1
kind: Job
metadata:
  name: demo-seed
  namespace: $NS
spec:
  backoffLimit: 3
  ttlSecondsAfterFinished: 3600
  template:
    spec:
      restartPolicy: OnFailure
      containers:
        - name: psql
          image: ${POSTGRES_IMAGE}
          command: ["sh", "-c", "psql -X -f /seed/seed.sql && psql -X -f /seed/seed-extra.sql"]
          env:
            - { name: PGHOST, value: demo-pg-rw }
            - { name: PGDATABASE, value: demo }
            - { name: PGUSER, valueFrom: { secretKeyRef: { name: demo-pg-app, key: username } } }
            - { name: PGPASSWORD, valueFrom: { secretKeyRef: { name: demo-pg-app, key: password } } }
            - { name: PGSSLMODE, value: require }
          volumeMounts: [{ name: seed, mountPath: /seed }]
      volumes:
        - name: seed
          configMap: { name: demo-seed }
YAML
kubectl -n $NS wait job/demo-seed --for=condition=Complete --timeout=300s
kubectl -n $NS logs job/demo-seed | tail -3
echo
echo "Demo database ready."
echo "  In the cluster : host demo-pg-rw.$NS.svc.cluster.local  port 5432  database demo"
echo "  User / password: pureuser / pureuser"
echo "  Schemas        : crm, hr, health, finance, shop, eu, legal, ops, archive"
