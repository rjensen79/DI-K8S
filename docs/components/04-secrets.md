# 04 Secrets and config

**Goal:** one script that creates every Secret and ConfigMap that the chart needs. The chart creates none.

## Tasks
1. Write `scripts/gen-secrets.sh` that reads `.env`.
2. Generate: RSA token key pair, keystore and truststore passwords, Keycloak admin password (`KEYCLOAK_ADMIN_PASSWORD` in `.env`, default `pureuser`; the guide policy is 10-64 chars, Keycloak rejects it in realm `onprem` (tested 2026-12-15), so `scripts/keycloak-admin.sh` removes that policy for a weak password), tenant ID (32 hex), `tenants.json`.
3. Create: `portal-secrets`, `portal-tenants-config`, `keycloak-master-admin`, `keycloak-realm-admin`, `onprem-image-pull`, DB secrets from 03.
4. Conditional: `portal-oauth-config` (external IdP), `ai-secrets` and `gcp-ai-sa-secret` (AI).
5. Make it idempotent. Do not overwrite existing passwords or keys on rerun.
6. Store generated values in an untracked folder or a secret manager. Add them to `.gitignore`.

## Result (2026-12-14)
- Run: `KUBECONFIG=<file> make secrets` (`scripts/gen-secrets.sh`). Input: `.env` (copy of `.env-template`, untracked), flat `key: value` lines. The script has no `yq` dependency.
- Created in namespace `di`: `portal-secrets`, `portal-tenants-config`, `keycloak-master-admin`, `keycloak-realm-admin`, `portal-db-credentials`, `portal-db-ca`, `keycloak-db-credentials`, `keycloak-db-ca`, ConfigMap `openshift-service-ca.crt` (holds our root CA).
- Skipped: `onprem-image-pull` (no registry credentials), `portal-oauth-config` (Keycloak is used), `ai-secrets` and `gcp-ai-sa-secret` (AI off).
- Idempotent: a second run created nothing and changed no secret.
- Host: `di.10-225-115-150.nip.io` (built from the worker IP when `host` is empty).
- Generated values stay only in the cluster. A rebuild creates new ones.
- [VERIFY] The DB secret names (`portal-db-credentials`, `portal-db-ca`, `keycloak-*`) are our choice. The chart values `credentialsSecret.*` must point to them.
- Updated after reading the real 5.2.0 chart: `tenants.json` is `{"tenants":[{"id":"<32 hex>","name":...}]}` (the chart reads only `id`). `portal-secrets` also has `SMK_DB_MASTER_KEYS` (random base64, 32 bytes) [VERIFY the format]. `onprem-image-pull` is created from `.env`. The tenant ID is the first 32 hex chars of SHA-1 of `portal` (the guide uses `uuidgen --sha1`, which gives a different value).
- [VERIFY] The password policy (10-64 chars, upper, lower, digit, special). Our passwords have 20 chars.
- [VERIFY] The `portal-secrets` keys, the `CUSTOM_CA` key, and whether `AGENT_TEMPLATES_DOCKER_*` accept the value `unset`.

## Done when
`kubectl get secret,cm -n <ns>` shows every item in the table in `docs/FINDINGS.md`.

## Open
Read the live "Secrets Reference" and "Tenant configuration" sections. They were only summarized. [VERIFY]
