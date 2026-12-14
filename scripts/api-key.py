#!/usr/bin/env python3
"""Make a DI API key and an MCP client config. Idempotent.
Usage: api-key.py <host> <user> <ca-file> <key-name> <days> <out-dir>
The login password comes from the environment: DI_PASSWORD.
Writes <out-dir>/di-api-key (the token) and <out-dir>/mcp.json (MCP client config). Both have mode 600.
The portal shows the token one time only. If the saved token still works, the script keeps it.
If it does not work, the script revokes the old key of the same name and makes a new one.
"""
import json, os, ssl, sys, urllib.error, urllib.request
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "addons", "analytic-engine"))
from di_login import login

host, user, cafile, name, days, out = sys.argv[1:7]
tok, ctx = login(host, user, os.environ["DI_PASSWORD"], cafile)


def call(method, path, body=None, bearer=None, hdr=None):
    h = {"Authorization": "Bearer " + (bearer or tok), "Content-Type": "application/json"}
    h.update(hdr or {})
    req = urllib.request.Request(f"https://{host}/api{path}", method=method, headers=h,
                                 data=json.dumps(body).encode() if body is not None else None)
    try:
        r = urllib.request.urlopen(req, context=ctx, timeout=60)
        return r.status, r.read().decode()
    except urllib.error.HTTPError as e:
        return e.code, e.read().decode(errors="replace")


def mcp_ok(key):
    """True if the MCP server accepts the key."""
    s, _ = call("POST", "/mcp", {"jsonrpc": "2.0", "id": 1, "method": "initialize", "params": {
        "protocolVersion": "2025-03-26", "capabilities": {}, "clientInfo": {"name": "di-k8s", "version": "1"}}},
        bearer=key, hdr={"Accept": "application/json, text/event-stream"})
    return s == 200


def write(path, text):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
    with os.fdopen(fd, "w") as f:
        f.write(text)
    os.chmod(path, 0o600)


os.makedirs(out, exist_ok=True)
keyfile = os.path.join(out, "di-api-key")
key = open(keyfile).read().strip() if os.path.exists(keyfile) else ""
if key and mcp_ok(key):
    print(f"API key '{name}' exists and works. Keeping it.")
else:
    s, body = call("GET", "/v1/api-keys?offset=0&limit=100")
    for k in (json.loads(body) if s == 200 else []):
        if k["name"] == name and k.get("status") == "ACTIVE":
            call("POST", f"/v1/api-keys/{k['id']}/revoke", {"reason": "replaced by deploy (token was lost)"})
            print(f"Revoked old key '{name}' ({k['id']}): its token is not saved.")
    s, body = call("POST", "/v1/api-keys", {"name": name, "durationDays": int(days), "roles": ["DC_API"]})
    if s != 201:
        sys.exit(f"Create API key failed [{s}]: {body[:300]}")
    r = json.loads(body)
    key = r["token"]
    if not mcp_ok(key):
        sys.exit("The new API key is not accepted by the MCP server (/api/mcp).")
    print(f"API key '{name}' created: id {r['id']}, valid {days} days.")

write(keyfile, key + "\n")
write(os.path.join(out, "mcp.json"), json.dumps({"mcpServers": {"di": {
    "type": "http", "url": f"https://{host}/api/mcp", "headers": {"Authorization": "Bearer " + key}}}}, indent=2) + "\n")
