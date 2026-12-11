# 05 Chart adaptation for vanilla K8s

**Goal:** run the `onprem-openshift` chart on vanilla K8s. This is the main risk.

## Tasks
1. Get registry access. Run `helm pull oci://repo-docker.1touch.io/v5/<brand>/helm/onprem-openshift --version <v> --untar`.
2. Ask the vendor for a generic-K8s chart or Ingress support. If yes, stop here.
3. Read the templates. List every OpenShift-only object or field: `Route`, service CA annotations (`service.beta.openshift.io/serving-cert-secret-name`), `openshift-service-ca.crt` use, SecurityContext/SCC settings, NetworkPolicy labels for the router.
4. Check `values.yaml` for switches (Ingress, TLS, router labels) that avoid patching.
5. If patching is needed, use `helm template` + a post-renderer (kustomize), not a fork:
   - Route -> Ingress (path routing `/`, `/api`, `/keycloak`) for the ingress class from 02.
   - Service CA annotation -> cert-manager `Certificate` that writes `portal-tls`, `frontend-tls`, `keycloak-tls`.
   - Create ConfigMap `openshift-service-ca.crt` with our CA, key `service-ca.crt` [VERIFY key name].
   - NetworkPolicy ingress selector -> label of the ingress namespace.
6. If the chart installs a `Route` CRD object, the install fails without the CRD. The post-renderer must remove it.
7. Keep patches in `helm/` and test with `helm template | kubectl apply --dry-run=server`.

## Done when
`helm template` output has no OpenShift-only kinds and passes `kubectl apply --dry-run=server` on the cluster.
