# 07 Verify and smoke tests

**Goal:** prove that the install works, and that the result is repeatable.

## Tasks
1. `scripts/verify.sh`: pods Ready, Ingress has an address, certificates Ready.
2. Health: `curl -k https://<host>/api/actuator/health` returns `{"status":"UP"}` [VERIFY].
3. Login: the UI redirects to Keycloak (or Okta) and a test user with `tenant_id` can sign in.
4. HTTPS access from the Mac: test port 443 directly. Port 443 is expected to be open (not yet tested). If it is closed, the user will get it opened. Fallback: `kubectl port-forward` or a lab host.
5. Test a clean rebuild: `make delete` then full `make` from zero. Record the time.

## Result (2026-12-14)
- Run: `make verify` (`scripts/verify.sh`, read-only, exit code 0 = pass). Login part: `scripts/login-test.py` (Keycloak authorization code flow with PKCE, TLS checked against our own CA from `cert-manager/di-root-ca`).
- 25 checks pass: nodes, PostgreSQL, StorageClass, deployments, pods, certificates, Ingress address, restarts; HTTP -> HTTPS (301); frontend 200 over verified HTTPS; Keycloak issuer equals the public URL; portal API gives 401 without a token; portal health UP inside the pod; login page, login, code exchange, `tenant_id` (32 hex), `roles_onetouch` = `DC_ADMIN`; the portal accepts the token.
- Port 443 from the Mac works (task 4 done).
- The health check `https://<host>/api/actuator/health` returns 401, not `{"status":"UP"}`: the portal needs a token there. We check health inside the pod instead.
- Limit of the API check: the portal has no cheap authenticated endpoint that we know. We call `/api/version` (404). A 404 with a token and a 401 without a token prove that authentication works. `/api/users/me` returns 500 (`EmptyConfiguration`, the optional user-management module is not configured). No functional test of scans, data sources, or the UI in a browser yet.
- Lesson: Keycloak imports the realm only once. The first install used a wrong `tenant_id` in the realm, and the portal answered `Unknown tenant`. After the fix in `portal-tenants-config` we deleted the realm (`DELETE /keycloak/admin/realms/onprem` with the master admin) and restarted Keycloak. If the tenant ID changes, do the same.
- Clean rebuild (task 5), done 2026-12-14 with the user's approval: `make rebuild` (`scripts/rebuild.sh --delete`, now also `make delete` then `make deploy`). It destroyed `rjensen-di` and built everything again. The smoke tests passed 25 of 25.

  | Phase | Time |
  |---|---|
  | Delete cluster | 73 s |
  | Create cluster (k8s-simple) | 260 s |
  | Add-ons and PostgreSQL | 128 s |
  | Secrets | 37 s |
  | Chart and override | 2 s |
  | Install DI | 182 s |
  | Smoke tests | 36 s |
  | **Total** | **718 s (about 12 min)** |

- The worker got a new DHCP address (10.225.115.150 -> .153), so the host changed to `di.10-225-115-153.nip.io`. The scripts take the host from the worker IP, so nothing needed a change. Docs and tests that name the old IP are examples only.
- The rebuild needed no manual step. The tenant ID, realm, and secrets were correct on the first run (the realm lesson above does not repeat on a fresh cluster).
- Not tested: a rebuild without `--delete` on an existing cluster (idempotence of the full flow); the DHCP lease changing while DI runs.

## Done when
The health check returns UP and a user can log in.
