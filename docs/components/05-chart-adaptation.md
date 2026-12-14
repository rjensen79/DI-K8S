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

## Result with a MOCK chart (2026-12-14)
The real chart is not available (no registry credentials). We built a mock to test the method. The mock follows only the summarized guide, so it can differ from the real chart.
- Mock chart: `mock-chart/onprem-openshift/`. It has OpenShift-only features: `Route` objects, Service annotation `serving-cert-secret-name`, a ConfigMap `openshift-service-ca.crt` mount, an init container that fails without `portal-secrets` keys, and NetworkPolicies for the OpenShift router.
- Post-renderer: Helm plugin `helm/di-postrender/` (Python + PyYAML in `helm/di-postrender/.venv`, made on first run). **Helm 4 takes only a plugin name for `--post-renderer`, not a script path.** Install: `helm plugin install helm/di-postrender --verify=false` (`helm/render-check.sh` does it).
- Patches: Route -> Ingress (class `traefik`, issuer `di-ca`); Service CA annotation -> cert-manager `Certificate` with the same secret name; NetworkPolicy router selector -> `kubernetes.io/metadata.name: traefik`; other `*.openshift.io` annotations removed. The script fails if an OpenShift apiVersion is left. Settings: `DI_INGRESS_CLASS`, `DI_CLUSTER_ISSUER`, `DI_INGRESS_NAMESPACE`, `DI_NAMESPACE`.
- Check: `make chart-check` (or `CHART=<ref>`): `helm template`, post-render, `kubectl apply --dry-run=server`. The raw chart fails with "no matches for kind Route". The patched output passes.
- Real install test (release `onprem-mock` in `di`, then removed): all 3 pods Ready, 4 certificates Ready, Ingress has the worker address. From the Mac, `https://di.10-225-115-150.nip.io/`, `/api`, and `/keycloak` return 200 with the right component.
- Gaps in the patch:
  - Route `insecureEdgeTerminationPolicy: Redirect` is not converted. HTTP returns 200 instead of a redirect to HTTPS. Add a Traefik redirect middleware.
  - Three Ingresses use one TLS secret `di-ingress-tls`. It worked here. Check for cert-manager conflicts with the real chart.
  - Route `reencrypt` or `passthrough` termination, `inject-cabundle` ConfigMaps, and SCC settings are not handled. We do not know whether the real chart uses them.
  - Traefik uses hostNetwork, and Flannel does not enforce NetworkPolicy. The policy patch is untested for enforcement.
- When the real chart arrives: run tasks 1 to 4 above, then change the patches to match what the chart contains.

## Real chart findings (2026-12-14)
Registry access works (`helm registry login repo-docker.1touch.io`). Tag `5.2.0` exists for brands `ibm`, `edi`, `comforte`. Brands `kontxtual`, `dtg`, `gis` only have `5.2.0-rc.1`.
- `ibm` and `edi` charts are identical, except `global.brand` in `values.yaml` (`ibm` vs `edi`). `comforte` adds an AI component (`deployment.ai.yaml`, `service.ai.yaml`). We run with AI off.
- Templates: frontend, portal, keycloak (Deployment, Service, Route), NetworkPolicy, HPA, PDB, ServiceAccount, `configmap.brands-map.yaml`, `configmap.keycloak-realm.yaml`, `configmap.oauth.yaml`, `secret.keycloak.yaml`, `openshift.yaml`.
- The Routes use `termination: reencrypt` with backend port `https`. Our mock used `edge`. The post-renderer must make Traefik talk HTTPS to the pods and trust our CA (Traefik `ServersTransport` or Ingress annotations).
- The chart uses Helm `lookup` for the tenants Secret and `openshift-service-ca.crt`. `helm template` has no cluster access, so `lookup` returns nothing there. Use `helm template --dry-run=server` or a real install to test.
- Brand: first `ibm`, changed to `edi` on 2026-12-14 (the user did not want IBM branding and the "5.0" in the UI). `.env`: `DI_BRAND=edi`, `DI_CHART_VERSION=5.2.0`. The brand only changes `global.brand` (and the brands-map ConfigMap). The UI image holds brand folders `ibm`, `edi`, `kontxtual`, `comforte` in `/etc/brands`. Only `ibm` has `licenses/index.json` (vendor IBM, program 5900-AMV, version "5.0"): this is where the "5.0" in the UI came from. The product version is 5.2.0 (chart and app); the frontend image is 1.414.1 and the portal image is 1.235.1. Portal feature flags also depend on the brand (`brand_edi` vs `brand_ibm`) [VERIFY the differences].
- Real chart needs (from `templates/_validation.tpl`): `portal-secrets` keys `TOKEN_KEY`, `TOKEN_PUBLIC_KEY`, `SMK_DB_MASTER_KEYS`, `TLS_KEYSTORE_PASSWORD`, `AGENT_TEMPLATES_DOCKER_USERNAME`, `AGENT_TEMPLATES_DOCKER_PASSWORD`. `tenants.json` is `{"tenants":[{"id":"<32 hex>",...}]}`. `scripts/gen-secrets.sh` now creates all of these.
- Chart values: `helm/override.yaml.tpl` (host, brand, pull secret, DB names and secrets, SSL `verify-full`, tenants secret). `scripts/render-override.sh` writes `build/override.yaml`. `scripts/pull-chart.sh` pulls the chart into `build/chart/` (both in `build/`, ignored by Git).
- Post-renderer, added for the real chart: for `reencrypt` Routes it creates a Traefik `ServersTransport` per Service (`serverName <svc>.<ns>.svc`, CA from the cert-manager secret of that Service) and annotates the Service with `serversscheme: https`. `DI_BACKEND_INSECURE=1` skips the certificate check.
- Redirect: Traefik now redirects HTTP to HTTPS for all hosts (`addons/traefik-values.yaml`). Tested: 301.
- Check, real chart: `DRY_RUN_SERVER=1 helm/render-check.sh build/chart/onprem-openshift -f build/override.yaml`. Result: Route -> Ingress x3, ServersTransport x3, Certificate x3, all objects pass `--dry-run=server`. The chart `lookup` checks pass too (secrets exist).
- Not tested yet: a real install (component 06). Open risks: Traefik trusting the pod certificates through `rootCAsSecrets` with `ca.crt`; the format of `SMK_DB_MASTER_KEYS`; the extra fields in `tenants.json`; init container `certificate-converter` with our CA.

## Done when
`helm template` output has no OpenShift-only kinds and passes `kubectl apply --dry-run=server` on the cluster.
