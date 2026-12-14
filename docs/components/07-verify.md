# 07 Verify and smoke tests

**Goal:** prove that the install works, and that the result is repeatable.

## Tasks
1. `scripts/verify.sh`: pods Ready, Ingress has an address, certificates Ready.
2. Health: `curl -k https://<host>/api/actuator/health` returns `{"status":"UP"}` [VERIFY].
3. Login: the UI redirects to Keycloak (or Okta) and a test user with `tenant_id` can sign in.
4. HTTPS access from the Mac: test port 443 directly. Port 443 is expected to be open (not yet tested). If it is closed, the user will get it opened. Fallback: `kubectl port-forward` or a lab host.
5. Test a clean rebuild: `make delete` then full `make` from zero. Record the time.

## Done when
The health check returns UP and a user can log in.
