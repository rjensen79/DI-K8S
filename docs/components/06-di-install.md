# 06 DI install

**Goal:** `make install` deploys DI with one command.

## Tasks
1. Create the namespace.
2. Render `override.yaml` from `inventory.yaml` (host, auth provider, AI flag, secret names, `global.registry`).
3. Run `helm upgrade --install onprem <chart> --version <v> -n <ns> -f override.yaml --post-renderer <script>`. Use `--wait --timeout`.
4. Check the resource quota against the minimum resources in `docs/FINDINGS.md`.
5. Add `scripts/preflight.sh`: node Ready, helm version, DNS for `host`, registry login, StorageClass, ingress, cert-manager, PostgreSQL reachable.

## Result (2026-12-14)
- Order: `make addons`, `make secrets`, `make chart`, `make override`, `make install` (all read `.env`). `make install` runs `helm upgrade --install onprem build/chart/onprem-openshift -n di -f build/override.yaml --post-renderer di-postrender --wait --timeout 10m`.
- Release `onprem`, chart `onprem-openshift` 5.2.0 (brand `ibm`), revision 3. Pods `frontend`, `keycloak`, `portal` are 1/1 Ready. Use: about 80 mCPU and 1.3 GiB for the three pods.
- URL: `https://di.10-225-115-150.nip.io/` (200). HTTP redirects to HTTPS (301). `/keycloak/realms/onprem/.well-known/openid-configuration` returns 200. The portal started and its database update ran ("Updating finished success"). No ERROR lines in the portal log.
- `https://.../api/actuator/health` returns 401 from outside (it needs a token). Inside the pod, `/actuator/health` shows `UP`.
- Fixes needed during the install (all now in the repo):
  1. Pods with `runAsNonRoot` and no `runAsUser` failed ("image has non-numeric user" and "will run as root"). OpenShift assigns a user ID. The post-renderer now sets `runAsUser 1001`, `runAsGroup 0`, `fsGroup 0`.
  2. `SMK_DB_MASTER_KEYS` must be `v<N>:<base64>`. The portal error message says this. `gen-secrets.sh` creates `v1:<base64 of 32 random bytes>`. The key size is a guess, but the portal accepted it.
  3. `tenants.json` must be `{"tenants":[{"id","user","db_name","password"}]}`. The `id` is UUIDv5(OID namespace, db_name) without dashes. We read this in the portal image (`OnPremCredentialsProvider`).
- Traefik trusted the pod certificates with `rootCAsSecrets` (no insecure fallback needed). The frontend, and the Keycloak realm over HTTPS, work through Ingress.
- Login: the realm admin is in secret `keycloak-realm-admin` (keys `username`, `password`, `email`). The Keycloak master admin is in `keycloak-master-admin`. Read them with `kubectl -n di get secret <name> -o jsonpath='{.data.password}' | base64 -d`.
- Not done: `scripts/preflight.sh`; a login test in a browser; the registry pull of images was fine (no pull errors).

## Done when
All DI pods are Running and Ready.
