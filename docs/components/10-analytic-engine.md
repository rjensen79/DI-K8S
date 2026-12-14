# 10 Analytic Engine

**Goal:** a running engine, so that a DI deployment changes from Offline to Online and scans can start.

## Why it is needed
- "Add Deployment" in the DI UI only makes a record. The status stays **Offline** until an engine runs and registers.
- The Native, self-managed engine is delivered as a Docker Compose template (portal image: `templates/onprem/docker/docker-compose.yml`).
  The Bridge type uses the Helm chart `micro-dce`, which also needs Kafka and PostgreSQL. We do not use it.
- Engine parts: `scanner` (Go), `cp` (content processor, Java), optional `slm` (AI classifier). Init tasks (`di-init-ae`) make the truststore, the key pair, and the token file.

## Design
- `make ae` runs `addons/analytic-engine/install.sh`. `make ae-delete` deletes namespace `di-ae`.
- `fetch-template.py` gets the template from the portal API. It logs in as the Keycloak realm admin (`di_login.py`, PKCE), finds the deployment `AE_DEPLOYMENT_NAME` (default `cluster scanner`) or creates it, and downloads a new compose file. API: `GET /api/scanner/management/list`, `POST /api/scanner/management/template/onprem`, `PUT /api/scanner/management/template/onprem/{id}` with body `{"scannerDetails":{name,geoRegion,country,...}}`. A new download makes new registration tokens.
- `make ae TEMPLATE=<file>` skips the API and uses a template that you downloaded in the UI.
- `convert.py` converts the compose file to Kubernetes manifests. The file holds the registration tokens, the deployment ID, and the CA of the portal.
- Mapping: init services -> initContainers; `*-truststore` volumes -> emptyDir; `*-keys` and `*-token` volumes -> PVC (local-path); `cm-ca` config -> ConfigMap; tokens and keys in env -> one Secret per engine; `cp` and `slm` -> Service; compose limits -> requests and limits.
- Registry login: Secret `ae-registry` from `REGISTRY_USER` and `REGISTRY_PASSWORD` in `.env`.
- Generated manifests go to `build/analytic-engine/manifests.yaml` (mode 600, ignored by git, holds tokens).

## In `make deploy`
- Step 6 runs `install.sh` after the DI install (skip with `AE_ENABLED=false`). Step 7 is the smoke tests. `verify.sh` checks both Deployments and that the portal shows the deployment ONLINE. `overview.sh` has an Analytic Engine row.
- `install.sh` is idempotent: if `cp` and `scanner` are Available, it does nothing. `make ae AE_FORCE=1` makes a new template (new tokens) and applies it again.

## Rules
- The registration token works once and only for a short time. The refresh token is kept in the PVC. If a pod starts before the token is used and the token has expired, download the template again and run `make ae` again.
- Do not delete the `ae-*-token` PVCs without a new template. The engine cannot register again with the old token.
- The portal CA must be in the template (`cm_ca_pem`). It comes from the portal truststore. This needs the truststore password fix in `gen-secrets.sh` (same password for keystore and truststore).

## Status
- Done (2026-12-14): `make ae` (deployment renamed from `postgres` to `cluster scanner` through `PUT /api/scanner/management/edit/{id}`) -> `cp` and `scanner` Ready in about 70 s, deployment ONLINE, version 1.37.6, two active tokens.
- Scan test done (2026-12-14): `addons/demo-data/scan.sh` scanned all 5 demo datasources through the "cluster scanner". Pods `cp` and `scanner` were Ready, with no restarts.
  - STATISTIC scans 43-47 and STANDARD scans 48-52: all COMPLETED. Both rounds took 67 s in total.
  - Classified elements (MCP `count_elements`): PostgreSQL `demo-pg-rw` 8, SMB `share` 45, `projects` 19, `public` 5, `backup` 1.
  - PostgreSQL: risk medium, sensitivity critical.
  - Errors: 20 parse errors in scan 48 (SMB `share`), none in the other scans. The files are `Customers/support-mails/mail-*.txt`. They start with `From:`/`To:`/`Subject:`, so `cp` reads them as e-mail. The e-mail parser rejects them ("The email file could not be processed"). The scan still completes, but DI does not classify these 20 files. This is a demo-data issue (component 09), not an engine issue. A possible fix: give the files full RFC 822 headers (`Date`, `Message-ID`, `MIME-Version`) or a body without mail headers. Not tested.
