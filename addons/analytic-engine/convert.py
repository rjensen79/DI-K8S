#!/usr/bin/env python3
"""Convert the DI Analytic Engine docker-compose.yml (Add Deployment -> Download Template) to Kubernetes manifests.

Usage: convert.py <docker-compose.yml> <namespace> > manifests.yaml
Mapping:
  init-* services        -> initContainers of the engines that depend on them
  *-truststore volumes   -> emptyDir (rebuilt at each start)
  *-keys, *-token volumes-> PVC (the refresh token must survive restarts: the registration token works once)
  configs (cm-ca)        -> ConfigMap, mounted as a file
  cp, scanner, slm       -> Deployment (+ Service for cp and slm)
  token and key values   -> Secret per engine (secretKeyRef), not plain env
The registry login Secret (ae-registry) is made by install.sh, not here.
"""
import re, sys, yaml

SECRET_RE = re.compile(r"(TOKEN|KEY|AUTHORIZATION|HEADERS)")
PORTS = {"cp": 8443, "slm": 8000}   # services that other engines reach by name
LABEL = "app.kubernetes.io/part-of"


def sval(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    return str(v)


def resolve(v):
    """Resolve ${VAR:-default} to default (compose variables are not set here)."""
    return re.sub(r"\$\{[A-Za-z0-9_]+:-([^}]*)\}", r"\1", sval(v))


def qty_mem(v):
    m = re.fullmatch(r"(\d+)([KMGkmg])i?[Bb]?", resolve(v))
    return f"{m.group(1)}{m.group(2).upper()}i" if m else resolve(v)


def milli(v):
    return int(float(resolve(v)) * 1000)


def mem_half(v):
    m = re.fullmatch(r"(\d+)([KMG])i", qty_mem(v))
    return f"{max(int(m.group(1)) // 2, 1)}{m.group(2)}i" if m else qty_mem(v)


def vol_kind(name):
    return "pvc" if name.endswith(("-keys", "-token")) else "empty"


def main(path, ns):
    c = yaml.safe_load(open(path))
    services, docs = c["services"], []
    meta = lambda n, kind, extra=None: {"apiVersion": extra or "v1", "kind": kind,
                                         "metadata": {"name": n, "namespace": ns, "labels": {LABEL: "analytic-engine"}}}

    docs.append({"apiVersion": "v1", "kind": "Namespace", "metadata": {"name": ns}})

    # configs -> ConfigMaps
    cfg_files = {}
    for name, cfg in (c.get("configs") or {}).items():
        cm = meta("ae-" + name, "ConfigMap")
        cm["data"] = {"content": sval(cfg.get("content", "")) + "\n"}
        docs.append(cm)
        cfg_files[name] = "ae-" + name

    # PVCs for key and token volumes
    for v in (c.get("volumes") or {}):
        if vol_kind(v) == "pvc":
            p = meta("ae-" + v, "PersistentVolumeClaim")
            p["spec"] = {"accessModes": ["ReadWriteOnce"], "resources": {"requests": {"storage": "64Mi"}}}
            docs.append(p)

    def container(name, s, init):
        env = {k: resolve(v) for k, v in (s.get("environment") or {}).items()}
        ct = {"name": name, "image": s["image"], "imagePullPolicy": "IfNotPresent"}
        if s.get("entrypoint"):
            ct["command"] = list(s["entrypoint"])
        if s.get("command"):
            ct["args"] = [sval(a) for a in s["command"]]
        plain, secret = [], {}
        for k, v in env.items():
            if SECRET_RE.search(k) and v and not v.startswith("/"):
                secret[k] = v
            else:
                plain.append({"name": k, "value": v})
        refs = [{"name": k, "valueFrom": {"secretKeyRef": {"name": "ae-" + name, "key": k}}} for k in secret]
        if plain or refs:
            ct["env"] = plain + refs
        sc = {"allowPrivilegeEscalation": False}
        caps = {"drop": ["ALL"]}
        if s.get("cap_add"):
            caps["add"] = list(s["cap_add"])
        sc["capabilities"] = caps
        if init:   # compose: user "0:0" for init tasks (they chown files to the engine user)
            sc["runAsUser"] = 0
            # allowPrivilegeEscalation false is fine: root already has the capabilities that we add
        ct["securityContext"] = sc
        lim = ((s.get("deploy") or {}).get("resources") or {}).get("limits") or {}
        if lim.get("cpus") and lim.get("memory"):
            ct["resources"] = {
                "requests": {"cpu": f"{max(milli(lim['cpus']) // 4, 50)}m", "memory": mem_half(lim["memory"])},
                "limits": {"cpu": f"{milli(lim['cpus'])}m", "memory": qty_mem(lim["memory"])}}
        mounts = []
        for vm in s.get("volumes") or []:
            vname, mpath, *mode = vm.split(":")
            m = {"name": vname, "mountPath": mpath}
            if mode and mode[0] == "ro":
                m["readOnly"] = True
            mounts.append(m)
        for cf in s.get("configs") or []:
            mounts.append({"name": "cfg-" + cf["source"], "mountPath": cf["target"], "subPath": "content", "readOnly": True})
        if mounts:
            ct["volumeMounts"] = mounts
        return ct, secret

    for name, s in services.items():
        if name.startswith("init-"):
            continue
        init_cts, vols, cfgs = [], set(), set()
        for dep in (s.get("depends_on") or {}):
            ict, _ = container(dep, services[dep], True)
            init_cts.append(ict)
            for vm in services[dep].get("volumes") or []:
                vols.add(vm.split(":")[0])
            for cf in services[dep].get("configs") or []:
                cfgs.add(cf["source"])
        ct, secret = container(name, s, False)
        for vm in s.get("volumes") or []:
            vols.add(vm.split(":")[0])
        if secret:
            sec = meta("ae-" + name, "Secret")
            sec["type"] = "Opaque"
            sec["stringData"] = secret
            docs.append(sec)
        volumes = []
        for v in sorted(vols):
            if vol_kind(v) == "pvc":
                volumes.append({"name": v, "persistentVolumeClaim": {"claimName": "ae-" + v}})
            else:
                volumes.append({"name": v, "emptyDir": {}})
        for cf in sorted(cfgs):
            volumes.append({"name": "cfg-" + cf, "configMap": {"name": cfg_files[cf]}})
        replicas = int((s.get("deploy") or {}).get("replicas", 1))
        d = meta(name, "Deployment", "apps/v1")
        d["metadata"]["labels"]["app"] = name
        d["spec"] = {
            "replicas": replicas,
            "strategy": {"type": "Recreate"},   # RWO volumes, one writer of the refresh token at a time
            "selector": {"matchLabels": {"app": name}},
            "template": {
                "metadata": {"labels": {"app": name}},
                "spec": {"imagePullSecrets": [{"name": "ae-registry"}],
                         "initContainers": init_cts, "containers": [ct], "volumes": volumes}}}
        if not init_cts:
            del d["spec"]["template"]["spec"]["initContainers"]
        docs.append(d)
        if name in PORTS:
            sv = meta(name, "Service")
            sv["spec"] = {"selector": {"app": name}, "ports": [{"port": PORTS[name], "targetPort": PORTS[name]}]}
            docs.append(sv)

    yaml.safe_dump_all(docs, sys.stdout, sort_keys=False, default_flow_style=False)


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
