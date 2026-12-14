#!/usr/bin/env python3
"""Get the Analytic Engine template (docker-compose.yml) from the DI portal API, like the UI button
"Download Template". Finds the deployment by name or creates it. A new download makes new registration tokens.
Usage: fetch-template.py <host> <user> <ca-file> <deployment-name> <region> <country> <out-file>   (password: env DI_PASSWORD)
"""
import hashlib, json, os, sys, urllib.error, urllib.request
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from di_login import login

host, user, cafile, name, region, country, out = sys.argv[1:8]
tok, ctx = login(host, user, os.environ["DI_PASSWORD"], cafile)
API = f"https://{host}/api/scanner/management"


def call(method, path, body=None):
    req = urllib.request.Request(API + path, method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
    try:
        r = urllib.request.urlopen(req, context=ctx, timeout=120)
        return r.status, dict(r.headers), r.read()
    except urllib.error.HTTPError as e:
        sys.exit(f"{method} {path} failed [{e.code}]: {e.read()[:400].decode(errors='replace')}")


_, _, raw = call("GET", "/list")
found = [d for d in json.loads(raw) if d["name"] == name]
if found and (found[0]["type"] != "NATIVE" or found[0]["provider"] != "DOCKER"):
    sys.exit(f"Deployment '{name}' exists but is not a Native self-managed deployment ({found[0]['type']}/{found[0]['provider']})")
details = {"scannerDetails": {"name": name, "geoRegion": region, "country": country, "city": "", "owner": "", "tags": [], "description": ""}}
if found:
    print(f"Deployment '{name}' exists ({found[0]['id']}, {found[0]['status']}). Making a new template.", file=sys.stderr)
    _, hdr, body = call("PUT", f"/template/onprem/{found[0]['id']}", details)
else:
    print(f"Creating deployment '{name}'.", file=sys.stderr)
    _, hdr, body = call("POST", "/template/onprem", details)
want = {k.lower(): v for k, v in hdr.items()}.get("x-template-sha256")
if want and hashlib.sha256(body).hexdigest() != want:
    sys.exit("Template checksum does not match X-Template-SHA256")
fd = os.open(out, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)   # holds registration tokens
with os.fdopen(fd, "wb") as f:
    f.write(body)
print(f"Template written to {out}", file=sys.stderr)
