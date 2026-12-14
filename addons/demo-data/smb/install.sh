#!/usr/bin/env bash
# Installs the demo Windows file share (SMB, Samba) with fake sensitive files in namespace demo-data. Idempotent.
# Usage: KUBECONFIG=<file> addons/demo-data/smb/install.sh        (remove: kubectl delete ns demo-data)
set -euo pipefail
cd "$(dirname "$0")"
. ../../../scripts/load-env.sh
source ../../versions.env
NS=demo-data

sed "s|SAMBA_IMAGE|${SAMBA_IMAGE}|" demo-smb.yaml | kubectl apply -f -

# Seed: a Job writes the files to the volume. The files are the same on every run (fixed seed).
kubectl -n $NS create configmap demo-smb-gen --from-file=gen_files.py=gen_files.py --from-file=gen_shares.py=gen_shares.py --dry-run=client -o yaml | kubectl apply -f -
kubectl -n $NS delete job demo-smb-seed --ignore-not-found --wait
kubectl apply -f - <<YAML
apiVersion: batch/v1
kind: Job
metadata:
  name: demo-smb-seed
  namespace: $NS
spec:
  backoffLimit: 3
  ttlSecondsAfterFinished: 3600
  template:
    spec:
      restartPolicy: OnFailure
      containers:
        - name: gen
          image: ${PYTHON_IMAGE}
          command: ["sh", "-c", "python /gen/gen_files.py /data && rm -rf /extra/exposed-backup && python /gen/gen_shares.py /extra && chown -R 1000:1000 /data /extra && chmod -R a+rX /data /extra"]
          volumeMounts:
            - { name: gen, mountPath: /gen }
            - { name: data, mountPath: /data }
            - { name: extra, mountPath: /extra }
      volumes:
        - name: gen
          configMap: { name: demo-smb-gen }
        - name: data
          persistentVolumeClaim: { claimName: demo-smb-data }
        - name: extra
          persistentVolumeClaim: { claimName: demo-smb-extra }
YAML
kubectl -n $NS wait job/demo-smb-seed --for=condition=Complete --timeout=300s
kubectl -n $NS logs job/demo-smb-seed | tail -2
kubectl -n $NS rollout status deploy/demo-smb --timeout=300s
echo
echo "Demo file share ready."
echo "  In the cluster : \\\\demo-smb.$NS.svc.cluster.local\\share   (port 445)"
echo "  User / password: pureuser / pureuser"
echo "  More shares    : \\\\demo-smb.$NS.svc.cluster.local\\public (low), \\projects (medium), \\backup (critical, open to guests)"
echo "  Folders        : HR, Finance, Customers, Health, IT, Legal, Marketing, UK, DevOps, Archive"
