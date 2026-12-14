"""Keycloak login (authorization code flow with PKCE, client onprem-spa). Returns an access token.
Same flow as scripts/login-test.py. Used by fetch-template.py."""
import base64, hashlib, html, http.cookiejar, json, re, secrets, ssl
import urllib.error, urllib.parse, urllib.request


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *a, **k):
        return None


def login(host, user, password, cafile):
    base = f"https://{host}"
    realm = f"{base}/keycloak/realms/onprem"
    ctx = ssl.create_default_context(cafile=cafile)
    opener = urllib.request.build_opener(urllib.request.HTTPSHandler(context=ctx),
                                         urllib.request.HTTPCookieProcessor(http.cookiejar.CookieJar()), NoRedirect())

    def call(url, data=None):
        req = urllib.request.Request(url, data=urllib.parse.urlencode(data).encode() if data else None)
        try:
            r = opener.open(req, timeout=30)
            return r.status, dict(r.headers), r.read().decode(errors="replace")
        except urllib.error.HTTPError as e:
            return e.code, dict(e.headers), e.read().decode(errors="replace")

    b64 = lambda b: base64.urlsafe_b64encode(b).rstrip(b"=").decode()
    verifier = b64(secrets.token_bytes(48))
    q = urllib.parse.urlencode({
        "client_id": "onprem-spa", "response_type": "code", "scope": "openid", "redirect_uri": base + "/",
        "state": secrets.token_hex(8), "code_challenge": b64(hashlib.sha256(verifier.encode()).digest()),
        "code_challenge_method": "S256", "nonce": secrets.token_hex(8)})
    _, _, page = call(f"{realm}/protocol/openid-connect/auth?{q}")
    m = re.search(r'action="([^"]*login-actions/authenticate[^"]+)"', page)
    if not m:
        raise SystemExit("Keycloak login page not found")
    _, hdr, _ = call(html.unescape(m.group(1)), {"username": user, "password": password, "credentialId": ""})
    code = urllib.parse.parse_qs(urllib.parse.urlparse(hdr.get("Location", "")).query).get("code", [None])[0]
    if not code:
        raise SystemExit("Keycloak login failed (no code)")
    status, _, body = call(f"{realm}/protocol/openid-connect/token", {
        "grant_type": "authorization_code", "client_id": "onprem-spa", "code": code,
        "redirect_uri": base + "/", "code_verifier": verifier})
    if status != 200:
        raise SystemExit(f"Token exchange failed [{status}]")
    return json.loads(body)["access_token"], ctx
