# 04 Secrets and config

**Goal:** one script that creates every Secret and ConfigMap that the chart needs. The chart creates none.

## Tasks
1. Write `scripts/gen-secrets.sh` that reads `inventory.yaml`.
2. Generate: RSA token key pair, keystore and truststore passwords, Keycloak admin passwords (policy: 10-64 chars), tenant ID (32 hex), `tenants.json`.
3. Create: `portal-secrets`, `portal-tenants-config`, `keycloak-master-admin`, `keycloak-realm-admin`, `onprem-image-pull`, DB secrets from 03.
4. Conditional: `portal-oauth-config` (external IdP), `ai-secrets` and `gcp-ai-sa-secret` (AI).
5. Make it idempotent. Do not overwrite existing passwords or keys on rerun.
6. Store generated values in an untracked folder or a secret manager. Add them to `.gitignore`.

## Done when
`kubectl get secret,cm -n <ns>` shows every item in the table in `docs/FINDINGS.md`.

## Open
Read the live "Secrets Reference" and "Tenant configuration" sections. They were only summarized. [VERIFY]
