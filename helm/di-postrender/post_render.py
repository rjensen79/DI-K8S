"""Helm post-renderer: adapts the OpenShift DI chart to vanilla Kubernetes.

Reads multi-document YAML on stdin, writes the patched documents on stdout.
Settings come from environment variables (all optional):
  DI_INGRESS_CLASS      Ingress class name           (default: traefik)
  DI_CLUSTER_ISSUER     cert-manager ClusterIssuer   (default: di-ca)
  DI_INGRESS_NAMESPACE  namespace of the ingress     (default: traefik)
  DI_RUN_AS_USER        numeric user for pods without one (default: 1001)
  DI_RUN_AS_GROUP       numeric group and fsGroup for those pods (default: 0)
  DI_NAMESPACE          release namespace, for certificate DNS names (default: di)

Patches:
  1. Route                      -> Ingress with a cert-manager TLS secret
  2. Service annotation
     service.beta.openshift.io/serving-cert-secret-name
                                -> cert-manager Certificate that writes the same secret
  3. NetworkPolicy selector
     network.openshift.io/policy-group: ingress
                                -> namespace label of our ingress controller
  4. Route with tls.termination "reencrypt" (HTTPS to the pods): the backend Service gets Traefik
     annotations and a Traefik ServersTransport. It checks the pod certificate against the
     cert-manager secret of that Service (key ca.crt) and the name <svc>.<ns>.svc.
     Set DI_BACKEND_INSECURE=1 to skip the check (lab fallback).
  5. Pods with runAsNonRoot and no runAsUser: set runAsUser, runAsGroup, and fsGroup.
     OpenShift assigns these from the namespace range. Vanilla Kubernetes does not, so images
     with a named or root user fail ("image has non-numeric user" or "will run as root").
     Group 0 matches the OpenShift convention for arbitrary user IDs.
  6. hash/<name> annotations (rollout triggers) get a stable hash of the Secret or ConfigMap data.
     The chart looks them up with kind "Secrets" / "ConfigMaps" (plural). Helm 4 does not find
     these, so the chart writes a RANDOM hash and every helm upgrade restarts all pods.
     The hash comes from the object in the rendered stream, or else from the cluster (kubectl).
  7. Remaining *.openshift.io annotations are removed.
  8. DI_RELAX_PASSWORD_POLICY=1: the realm import ConfigMap loses its passwordPolicy.
     Keycloak 26.8 stops the import when the admin password breaks the policy
     (error invalidPasswordMinLengthMessage), and the pod crash-loops.
The script fails when an OpenShift-only apiVersion is left in the output.
"""
import hashlib
import json
import os
import re
import subprocess
import sys

import yaml

INGRESS_CLASS = os.environ.get("DI_INGRESS_CLASS", "traefik")
ISSUER = os.environ.get("DI_CLUSTER_ISSUER", "di-ca")
INGRESS_NS = os.environ.get("DI_INGRESS_NAMESPACE", "traefik")
NAMESPACE = os.environ.get("DI_NAMESPACE", "di")
RELAX_PASSWORD_POLICY = os.environ.get("DI_RELAX_PASSWORD_POLICY", "") == "1"
BACKEND_INSECURE = os.environ.get("DI_BACKEND_INSECURE", "") == "1"
RUN_AS_USER = int(os.environ.get("DI_RUN_AS_USER", "1001"))
RUN_AS_GROUP = int(os.environ.get("DI_RUN_AS_GROUP", "0"))
SERVING_CERT = "service.beta.openshift.io/serving-cert-secret-name"


def route_to_ingress(route):
    spec = route["spec"]
    meta = route["metadata"]
    host = spec.get("host")
    port = spec.get("port", {}).get("targetPort", "http")
    port_ref = {"number": port} if isinstance(port, int) else {"name": port}
    rule = {
        "http": {
            "paths": [{
                "path": spec.get("path", "/"),
                "pathType": "Prefix",
                "backend": {"service": {"name": spec["to"]["name"], "port": port_ref}},
            }]
        }
    }
    if host:
        rule["host"] = host
    ingress = {
        "apiVersion": "networking.k8s.io/v1",
        "kind": "Ingress",
        "metadata": {
            "name": meta["name"],
            "labels": meta.get("labels", {}),
            "annotations": {"cert-manager.io/cluster-issuer": ISSUER},
        },
        "spec": {"ingressClassName": INGRESS_CLASS, "rules": [rule]},
    }
    if "namespace" in meta:
        ingress["metadata"]["namespace"] = meta["namespace"]
    if spec.get("tls") and host:
        ingress["spec"]["tls"] = [{"hosts": [host], "secretName": "di-ingress-tls"}]
    return ingress


def certificate_for(service):
    meta = service["metadata"]
    name = meta["name"]
    ns = meta.get("namespace", NAMESPACE)
    secret = meta["annotations"][SERVING_CERT]
    cert = {
        "apiVersion": "cert-manager.io/v1",
        "kind": "Certificate",
        "metadata": {"name": secret},
        "spec": {
            "secretName": secret,
            "issuerRef": {"name": ISSUER, "kind": "ClusterIssuer"},
            "dnsNames": [name, f"{name}.{ns}", f"{name}.{ns}.svc", f"{name}.{ns}.svc.cluster.local"],
            "privateKey": {"algorithm": "RSA", "size": 2048},
        },
    }
    if "namespace" in meta:
        cert["metadata"]["namespace"] = meta["namespace"]
    return cert


def servers_transport_for(service, tls_secret):
    name = service["metadata"]["name"]
    ns = service["metadata"].get("namespace", NAMESPACE)
    spec = {"serverName": f"{name}.{ns}.svc"}
    if BACKEND_INSECURE:
        spec["insecureSkipVerify"] = True
    else:
        spec["rootCAsSecrets"] = [tls_secret]
    doc = {
        "apiVersion": "traefik.io/v1alpha1",
        "kind": "ServersTransport",
        "metadata": {"name": name},
        "spec": spec,
    }
    if "namespace" in service["metadata"]:
        doc["metadata"]["namespace"] = service["metadata"]["namespace"]
    return doc


def annotate_for_https_backend(service):
    name = service["metadata"]["name"]
    ns = service["metadata"].get("namespace", NAMESPACE)
    ann = service["metadata"].setdefault("annotations", {})
    ann["traefik.ingress.kubernetes.io/service.serversscheme"] = "https"
    ann["traefik.ingress.kubernetes.io/service.serverstransport"] = f"{ns}-{name}@kubernetescrd"


def patch_network_policy(doc):
    def walk(node):
        if isinstance(node, dict):
            labels = node.get("matchLabels")
            if isinstance(labels, dict) and labels.get("network.openshift.io/policy-group") == "ingress":
                node["matchLabels"] = {"kubernetes.io/metadata.name": INGRESS_NS}
            for v in node.values():
                walk(v)
        elif isinstance(node, list):
            for v in node:
                walk(v)
    walk(doc)


def patch_pod_user(doc):
    if doc.get("kind") not in ("Deployment", "StatefulSet", "DaemonSet", "Job", "CronJob"):
        return
    spec = doc["spec"]
    if doc["kind"] == "CronJob":
        spec = spec["jobTemplate"]["spec"]
    pod = spec["template"]["spec"]
    sc = pod.get("securityContext") or {}
    if sc.get("runAsNonRoot") and "runAsUser" not in sc:
        sc["runAsUser"] = RUN_AS_USER
        sc.setdefault("runAsGroup", RUN_AS_GROUP)
        sc.setdefault("fsGroup", RUN_AS_GROUP)
        pod["securityContext"] = sc


_cluster_cache = {}


def data_hash(obj_data):
    return hashlib.sha256(json.dumps(obj_data or {}, sort_keys=True).encode()).hexdigest()


def cluster_data_hash(name):
    """Hash of .data of Secret/ConfigMap `name` in the release namespace, or a fixed value if unknown."""
    if name in _cluster_cache:
        return _cluster_cache[name]
    result = data_hash({"unknown": name})  # stable fallback (no cluster access, object missing)
    for kind in ("secret", "configmap"):
        try:
            out = subprocess.run(["kubectl", "-n", NAMESPACE, "get", kind, name, "-o", "json"],
                                 capture_output=True, text=True, timeout=30)
            if out.returncode == 0:
                result = data_hash(json.loads(out.stdout).get("data"))
                break
        except (OSError, subprocess.TimeoutExpired, ValueError):
            break
    _cluster_cache[name] = result
    return result


def stabilize_hash_annotations(docs):
    from_stream = {}
    for d in docs:
        if d.get("kind") in ("Secret", "ConfigMap"):
            data = d.get("data") or d.get("stringData") or {}
            from_stream[d["metadata"]["name"]] = data_hash(data)

    def fix(ann):
        for k in [k for k in (ann or {}) if k.startswith("hash/")]:
            name = k[len("hash/"):]
            ann[k] = from_stream.get(name) or cluster_data_hash(name)

    for d in docs:
        if d.get("kind") in ("Deployment", "StatefulSet", "DaemonSet"):
            fix(d.get("metadata", {}).get("annotations"))
            fix(d.get("spec", {}).get("template", {}).get("metadata", {}).get("annotations"))


def relax_password_policy(doc):
    """Set the realm passwordPolicy to empty in a ConfigMap that holds a realm import."""
    if doc.get("kind") != "ConfigMap":
        return
    data = doc.get("data") or {}
    for k, v in data.items():
        if isinstance(v, str) and '"passwordPolicy"' in v:
            data[k] = re.sub(r'"passwordPolicy"\s*:\s*"[^"]*"', '"passwordPolicy": ""', v)


def strip_openshift_annotations(doc):
    ann = doc.get("metadata", {}).get("annotations")
    if not ann:
        return
    for k in [k for k in ann if "openshift.io" in k]:
        del ann[k]
    if not ann:
        del doc["metadata"]["annotations"]


def main():
    docs = [d for d in yaml.safe_load_all(sys.stdin) if d]
    # Services that a reencrypt Route points to need an HTTPS backend setup.
    https_backends = {
        d["spec"]["to"]["name"]
        for d in docs
        if d.get("kind") == "Route" and d["spec"].get("tls", {}).get("termination") == "reencrypt"
    }
    out = []
    for d in docs:
        kind = d.get("kind")
        if kind == "Route":
            out.append(route_to_ingress(d))
            continue
        if kind == "NetworkPolicy":
            patch_network_policy(d)
        patch_pod_user(d)
        if kind == "Service":
            ann = d.get("metadata", {}).get("annotations", {})
            tls_secret = ann.get(SERVING_CERT)
            if tls_secret:
                out.append(certificate_for(d))
            if d["metadata"]["name"] in https_backends:
                if not tls_secret:
                    sys.exit(f'post-render: Service {d["metadata"]["name"]} has an HTTPS Route but no serving-cert annotation')
                out.append(servers_transport_for(d, tls_secret))
                annotate_for_https_backend(d)
        if RELAX_PASSWORD_POLICY:
            relax_password_policy(d)
        strip_openshift_annotations(d)
        out.append(d)
    stabilize_hash_annotations(out)
    left = [f'{d.get("kind")}/{d["metadata"]["name"]}' for d in out if "openshift.io" in d.get("apiVersion", "")]
    if left:
        sys.exit(f"post-render: OpenShift-only objects left: {left}")
    yaml.safe_dump_all(out, sys.stdout, sort_keys=False)


if __name__ == "__main__":
    main()
