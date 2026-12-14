#!/usr/bin/env python3
"""Logs in to DI like a browser: Keycloak authorization code flow with PKCE.
Checks: login form works, code exchange works, token has tenant_id and DC_ groups,
and the portal API accepts the token (and rejects a call without it).
Usage: login-test.py <host> <username> <ca-file>      (password in env DI_TEST_PASSWORD)
Exit code 0 = all checks passed.
"""
import base64, hashlib, html, http.cookiejar, json, os, re, secrets, ssl, sys
import urllib.error, urllib.parse, urllib.request

host, user, cafile = sys.argv[1], sys.argv[2], sys.argv[3]
password = os.environ["DI_TEST_PASSWORD"]
base = f"https://{host}"
realm = f"{base}/keycloak/realms/onprem"
redirect = f"{base}/"

ctx = ssl.create_default_context(cafile=cafile)
jar = http.cookiejar.CookieJar()


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


opener = urllib.request.build_opener(
    urllib.request.HTTPSHandler(context=ctx), urllib.request.HTTPCookieProcessor(jar), NoRedirect())
ok = True


def check(name, cond, extra=""):
    global ok
    ok &= bool(cond)
    print(f"  {'PASS' if cond else 'FAIL'}  {name} {extra}")


def call(url, data=None, headers=None):
    req = urllib.request.Request(url, data=urllib.parse.urlencode(data).encode() if data else None, headers=headers or {})
    try:
        r = opener.open(req, timeout=30)
        return r.status, dict(r.headers), r.read().decode(errors="replace")
    except urllib.error.HTTPError as e:
        return e.code, dict(e.headers), e.read().decode(errors="replace")


def b64(b):
    return base64.urlsafe_b64encode(b).rstrip(b"=").decode()


verifier = b64(secrets.token_bytes(48))
challenge = b64(hashlib.sha256(verifier.encode()).digest())
state = secrets.token_hex(8)
q = urllib.parse.urlencode({
    "client_id": "onprem-spa", "response_type": "code", "scope": "openid", "redirect_uri": redirect,
    "state": state, "code_challenge": challenge, "code_challenge_method": "S256", "nonce": secrets.token_hex(8)})

status, _, page = call(f"{realm}/protocol/openid-connect/auth?{q}")
m = re.search(r'<form[^>]*id="kc-form-login"[^>]*action="([^"]+)"', page) or re.search(r'action="([^"]*login-actions/authenticate[^"]+)"', page)
check("Keycloak login page loads (TLS verified with our CA)", status == 200 and m, f"[{status}]")
if not m:
    sys.exit(1)
action = html.unescape(m.group(1))

status, hdr, _ = call(action, data={"username": user, "password": password, "credentialId": ""})
loc = hdr.get("Location", "")
code = urllib.parse.parse_qs(urllib.parse.urlparse(loc).query).get("code", [None])[0]
check("Login with realm admin returns an authorization code", status == 302 and code, f"[{status}]")
if not code:
    sys.exit(1)
check("State is returned unchanged", urllib.parse.parse_qs(urllib.parse.urlparse(loc).query).get("state") == [state])

status, _, body = call(f"{realm}/protocol/openid-connect/token", data={
    "grant_type": "authorization_code", "client_id": "onprem-spa", "code": code,
    "redirect_uri": redirect, "code_verifier": verifier})
tok = json.loads(body) if status == 200 else {}
check("Code exchange gives tokens (PKCE)", "access_token" in tok, f"[{status}]")
if "access_token" not in tok:
    print(body[:300]); sys.exit(1)


def claims(jwt):
    p = jwt.split(".")[1]
    return json.loads(base64.urlsafe_b64decode(p + "=" * (-len(p) % 4)))


c = claims(tok["access_token"])
check("Issuer is the public Keycloak URL", c.get("iss") == realm, f"({c.get('iss')})")
check("Token has a 32-char tenant_id", re.fullmatch(r"[0-9a-f]{32}", str(c.get("tenant_id", ""))) is not None, f"({c.get('tenant_id')})")
roles = c.get("roles_onetouch") or []
check("Token has a DC_ADMIN role", any("DC_ADMIN" in r for r in roles), f"(roles_onetouch={roles})")

auth = {"Authorization": f"Bearer {tok['access_token']}"}
# /api/version does not exist in the portal: 404 with a token proves the request passed authentication
# and reached the application. 401 or 403 would mean the token was refused (for example an unknown tenant).
s_noauth, _, _ = call(f"{base}/api/version")
s_auth, _, _ = call(f"{base}/api/version", headers=auth)
check("Portal API rejects a call without a token", s_noauth in (401, 403), f"[{s_noauth}]")
check("Portal API accepts the Keycloak token (not 401/403)", s_auth not in (401, 403), f"[{s_auth}]")
sys.exit(0 if ok else 1)
