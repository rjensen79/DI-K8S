# Findings

Sources: DI 5.2.0 guide "Console Manager Helm" (fetched 2026-12-11) and the repo `~/Git/k8s-simple`.
Items marked [VERIFY] come from a summarized part of the page. Check them against the live page.

## 1. DI guide (Console Manager, Helm)

### Platform
- The guide targets OpenShift 4.10+ (Routes, Service CA Operator, `oc`). We must adapt it to vanilla K8s.
- Chart: `oci://repo-docker.1touch.io/v5/<brand>/helm/onprem-openshift`. Helm v4.x.
- The chart creates no application secrets. We create all secrets before install.
- No K8s version, node count, or license step is in the guide.
- Data Manager, Collector, and Analytic Engine are not in this guide. See `.../docs/5.2.0/Installation/Analytic-Engine-Deployment/`.
- The text mixes brand names (Everpure, IBM, kontxtual, comforte, edi). Confirm the `<brand>` path.
- Typos in the guide: "332-character UUID" (likely 32), garbled sentences.

### Minimum allocatable resources in the namespace
| Scenario | CPU | Memory |
|---|---|---|
| Keycloak, AI off (default) | 1.6 | 1.7 Gi |
| Keycloak, AI on | 3.6 | 5.7 Gi |
| External IdP (Okta), AI off | 0.6 | 650 Mi |
| External IdP (Okta), AI on | 2.6 | 4.7 Gi |

### Components
- frontend, portal, keycloak (optional), ai (optional).
- Routing under one host: `/` (frontend), `/api` (portal), `/keycloak` [VERIFY]. AI is internal only (port 8083).
- Ports: 443 in; portal -> PostgreSQL 5432; keycloak -> PostgreSQL 5432; all pods -> repo-docker.1touch.io 443.
- The chart creates one NetworkPolicy per component (`networkPolicy.enabled: true`). Ingress is limited to the router and the same namespace. Egress is open by default.

### PostgreSQL (not in the chart)
- Version 17.7 or newer. Portal and Keycloak can share an instance.
- SSD block storage only. Not HDD, NFS, or SMB.
- fio targets: WAL sync p99 <= 2000 us; random write >= 500 IOPS; random read >= 2000 IOPS; sequential read >= 200 MiB/s.
- SQL for each DB (portal and keycloak):
  ```
  CREATE DATABASE <db>;
  CREATE USER <user> WITH PASSWORD '<password>';
  GRANT ALL ON SCHEMA public TO <user>;
  GRANT CREATE ON DATABASE <db> TO <user>;
  ```
- Portal DB uses SSL by default. The CA certificate must be in a Secret.

### Identity
- Keycloak (default): deployed by the chart. Needs two admin Secrets (`keycloak-master-admin`, `keycloak-realm-admin`). Password policy: 10-64 chars, upper, lower, digit, special [VERIFY].
- External IdP (Okta): OIDC SPA app. Claims `roles_onetouch` (groups starting `DC_`) and `tenant_id`. Groups `DC_ADMIN`, `DC_USER`, `DC_VIEWER`. Needs ConfigMap `portal-oauth-config` (OIDC_CLIENT_ID, JWT_ISSUER) [VERIFY].
- `tenant_id` is a 32-char hex string. Example: `uuidgen --sha1 -n @oid -N "<db-name>" | tr -d '-'`.

### Secrets and ConfigMaps to create
| Name | Keys | When |
|---|---|---|
| `onprem-image-pull` | docker-registry secret | optional |
| `portal-secrets` | TOKEN_KEY, TOKEN_PUBLIC_KEY, TLS_KEYSTORE_PASSWORD, TLS_TRUSTSTORE_PASSWORD, AGENT_TEMPLATES_DOCKER_USERNAME/PASSWORD/REGISTRY, CUSTOM_CA (optional) | always |
| portal DB credentials secret | host, port, dbname, user, password | always |
| portal DB CA secret | ca.crt | when DB SSL is on |
| `portal-tenants-config` | tenants.json, DB_SSL, DB_HOST, DB_PORT, DB_NAME, DB_USER, DB_PASSWORD | always [VERIFY] |
| keycloak DB credentials and CA secrets | host, port, user, password; ca.crt | Keycloak |
| `keycloak-master-admin`, `keycloak-realm-admin` | username, password (email) | Keycloak |
| `portal-oauth-config` ConfigMap | OIDC_CLIENT_ID, JWT_ISSUER | external IdP |
| `ai-secrets`, `gcp-ai-sa-secret` | env vars; `gcp-ai-sa-key.json` | AI |

Token keys: `openssl genrsa -out token.key 2048` and `openssl rsa -in token.key -pubout -out token.pub`.

### Key values (`override.yaml`)
`host`, `imagePullSecrets`, `auth.provider` (keycloak|external), `auth.external.issuer`, `auth.external.clientId`, `components.ai.enabled`,
`components.portal.database.{ssl.enabled,credentialsSecret.*}`, `components.portal.secrets.dbCert.*`,
`components.portal.configs.tenants.name`, `auth.keycloak.database.{name,ssl.*,credentialsSecret.*}`,
`global.registry`, `global.imagePullPolicy`, `networkPolicy.*`.

### Verify and operate [VERIFY]
- `kubectl get pods,routes -n <ns>`; `curl -k https://<host>/api/actuator/health` returns `{"status":"UP"}`.
- Upgrade: rerun `helm upgrade --install`. Uninstall: `helm uninstall onprem`. Back up the DBs first.
- Known failures: init containers `certificate-converter` / `truststore-converter` crash when `portal-secrets` keys are missing or `openshift-service-ca.crt` is empty.

### Airgap
Zarf package `oci://repo-docker.1touch.io/v5/<brand>/zarf/onprem-openshift:<version>`. Mirror it, then set `global.registry`. Helm chart is separate (`helm pull`).

## 2. Base cluster repo (`~/Git/k8s-simple`)
- Thin wrapper around px-deploy. Deploys kubeadm K8s on vSphere (Staines). Flannel only. No storage, ingress, load balancer, or apps.
- Default: 1 master (4 vCPU, 8 GB) + 1 worker (8 vCPU, 32 GB). Template `templates/staines-k8s.yml` (`nodes`). Worker size: `WORKER_CPU`, `WORKER_MEMORY`. `NODES` in the Makefile must equal workers + 1.
- Ports from the Mac to the lab: 80, 22, 6443 work. Port 443 was noted as blocked, but the user expects it to be open. The user will get it opened if it is not. Not yet tested. NodePorts: not verified.
- Flannel does not enforce NetworkPolicy.
- DHCP scope is nearly full. Deployment name must be unique in vCenter.
- Shared environment: confirm before `deploy` or `delete`.

## 3. Gaps between the DI guide and the base cluster
| DI needs | Base cluster has | Action |
|---|---|---|
| OpenShift Routes | nothing | Ingress controller + Ingress/Gateway; adapt chart |
| Service CA Operator (auto TLS for `portal-tls`, `frontend-tls`, `keycloak-tls`) | nothing | cert-manager with a private CA |
| `openshift-service-ca.crt` ConfigMap (truststore init) | nothing | create ConfigMap with our CA in the namespace |
| SSD block storage class | none | CSI driver (px/Portworx, vSphere CSI, or local-path as fallback) |
| PostgreSQL 17.7+ | none | CloudNativePG operator or VM |
| LoadBalancer IP | none | MetalLB (or hostPort/NodePort on 80) |
| NetworkPolicy from "OpenShift router" | Flannel (no enforcement) | adjust selectors for the ingress namespace; or add a CNI later |
| DNS name for `host` | none | lab DNS record or `/etc/hosts` |
| Pull access to repo-docker.1touch.io | unknown | check egress and credentials |
