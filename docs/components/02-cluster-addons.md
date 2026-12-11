# 02 Cluster add-ons

**Goal:** replace the OpenShift services that DI expects.

| Need | OpenShift | Vanilla K8s choice |
|---|---|---|
| Block storage (SSD) | storage class | Portworx or vSphere CSI. Fallback: local-path-provisioner (lab only) |
| LoadBalancer IP | cloud / router | MetalLB, with an IP pool from the lab |
| HTTP routing | Route / Router | ingress-nginx or Contour (k8s-simple history used Contour + Gateway API) |
| TLS certificates | Service CA Operator | cert-manager with a private CA ClusterIssuer |
| Service CA bundle | `openshift-service-ca.crt` | ConfigMap with the same name, filled with our CA (see 05) |

## Tasks
1. Pick the storage backend (open question 4). Create a default StorageClass. Run fio on a test PVC and compare with the DI targets.
2. Install MetalLB, and set the IP pool.
3. Install the ingress controller. Plan ports 80 and 443. Mind that only 80/22/6443 pass from the Mac.
4. Install cert-manager. Create a self-signed root CA and a ClusterIssuer.
5. Install metrics-server (resource checks).
6. Put all versions and values in `addons/`. Install with one `make addons`.

## Done when
A test PVC binds, a test Service gets an external IP, a test Ingress answers over HTTPS with a cert from our CA.
