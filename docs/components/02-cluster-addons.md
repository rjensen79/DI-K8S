# 02 Cluster add-ons

**Goal:** replace the OpenShift services that DI expects.

| Need | OpenShift | Vanilla K8s choice |
|---|---|---|
| Block storage (SSD) | storage class | Decided: local-path-provisioner (lab only) |
| LoadBalancer IP | cloud / router | Decided: kube-vip with DHCP (experimental). Fallback: hostNetwork ingress on the worker, nip.io name from the worker IP |
| HTTP routing | Route / Router | ingress-nginx or Contour (k8s-simple history used Contour + Gateway API) |
| TLS certificates | Service CA Operator | cert-manager with a private CA ClusterIssuer |
| Service CA bundle | `openshift-service-ca.crt` | ConfigMap with the same name, filled with our CA (see 05) |

## Tasks
1. Pick the storage backend (open question 4). Create a default StorageClass. Run fio on a test PVC and compare with the DI targets.
2. Install kube-vip with DHCP for Service IPs. Test it early. If it fails, use hostNetwork ingress on the worker.
3. Install the ingress controller. Plan ports 80 and 443. Port 443 is expected to be open from the Mac (not yet tested).
4. Install cert-manager. Create a self-signed root CA and a ClusterIssuer.
5. Install metrics-server (resource checks).
6. Put all versions and values in `addons/`. Install with one `make addons`.

## Result (2026-12-14)
- Install: `KUBECONFIG=<file> make addons` (runs `addons/install.sh`). Versions are in `addons/versions.env`.
- Storage: local-path-provisioner v0.0.39, default StorageClass. A test PVC bound and a pod wrote to it. No fio test yet.
- cert-manager v1.21.3. ClusterIssuers: `selfsigned`, `di-ca` (root CA secret `cert-manager/di-root-ca`).
- metrics-server 3.14.0 (`--kubelet-insecure-tls`). `kubectl top nodes` works.
- kube-vip v1.2.4 with DHCP FAILED. The macvlan interface got no DHCP offer. A likely cause is the vSphere port group security policy (not confirmed). kube-vip was removed.
- Ingress: Traefik chart 43.2.0 (app v3.8.1), DaemonSet with hostNetwork on the worker (10.225.115.150), ports 80 and 443. I chose Traefik because ingress-nginx is retired [VERIFY]. DI chart annotations may need changes in component 05.
- Test: an Ingress with `cert-manager.io/cluster-issuer: di-ca` got a certificate. HTTP and HTTPS from the Mac returned 200. Port 443 is open.
- Risk: the worker IP is a DHCP lease. If it changes, the nip.io name changes. Ask for a DHCP reservation.
- Not done: fio test of storage.

## Done when
A test PVC binds, a test Service gets an external IP, a test Ingress answers over HTTPS with a cert from our CA.
