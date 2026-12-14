#!/usr/bin/env bash
# Writes build/px-deploy-defaults.yml from the VSPHERE_* values in .env.
# px-deploy reads vCenter access from a "defaults.yml". We start from the file that the px-deploy
# installer made (~/.px-deploy/defaults.yml, for the Kubernetes version and other defaults) and
# replace the keys that .env sets. The result has the vCenter password: it is in build/ (ignored by Git, mode 600).
# Usage: scripts/gen-px-defaults.sh      Prints the path of the file.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
BASE="$HOME/.px-deploy/defaults.yml"
[ -f "$BASE" ] || { echo "ERROR: $BASE not found. Install px-deploy first (see README, step 2)." >&2; exit 1; }
mkdir -p build
OUT="$DI_ROOT/build/px-deploy-defaults.yml"
python3 -I - "$BASE" "$OUT" <<'PY'
import json, os, sys
base, out = sys.argv[1], sys.argv[2]
e = os.environ
managed = {            # px-deploy key -> value ("" or None = keep the value from the base file)
    "cloud": "vsphere", "platform": "k8s",
    "vsphere_host": e.get("VSPHERE_HOST"), "vsphere_user": e.get("VSPHERE_USER"),
    "vsphere_password": e.get("VSPHERE_PASSWORD"), "vsphere_datacenter": e.get("VSPHERE_DATACENTER"),
    "vsphere_compute_resource": e.get("VSPHERE_COMPUTE_RESOURCE"), "vsphere_resource_pool": e.get("VSPHERE_RESOURCE_POOL"),
    "vsphere_datastore": e.get("VSPHERE_DATASTORE"), "vsphere_network": e.get("VSPHERE_NETWORK"),
    "vsphere_template": e.get("VSPHERE_TEMPLATE"), "vsphere_folder": e.get("VSPHERE_FOLDER"),
    "k8s_version": e.get("K8S_VERSION"),
}
managed = {k: v for k, v in managed.items() if v}
lines = [l for l in open(base).read().splitlines()
         if not any(l.startswith(k + ":") for k in managed)]
lines += [""] + [f"{k}: {json.dumps(v)}" for k, v in managed.items()]   # JSON string = valid YAML string
fd = os.open(out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
with os.fdopen(fd, "w") as f:
    f.write("\n".join(lines) + "\n")
PY
chmod 600 "$OUT"
echo "$OUT"
