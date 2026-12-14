#!/usr/bin/env python3
"""Register the demo endpoints (PostgreSQL, SMB share) in DI through the portal API: a credential (basic, SMK) and a datasource linked to it.
Idempotent: it finds existing items by name / connection and only makes what is missing.
Usage: register-di.py <host> <user> <ca-file> <scanner-name> <pg-host> <pg-port> <pg-db> <credential-name> [<smb-host> <smb-port> <smb-share>]
Passwords come from the environment: DI_PASSWORD (portal login), DEMO_PG_USER, DEMO_PG_PASSWORD (the database user).
The SMB share uses the same credential. An SMB error is a warning only (the PostgreSQL is already done).
Optional: DEMO_SMB_PARAMS = JSON with the connection params of the SMB datasource (replaces our default).
"""
import base64, json, os, sys, urllib.error, urllib.request
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "analytic-engine"))
from di_login import login
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import padding
from cryptography.hazmat.primitives.ciphers.aead import AESGCM

host, user, cafile, scanner_name, pg_host, pg_port, pg_db, cred_name = sys.argv[1:9]
smb = sys.argv[9:12]
tok, ctx = login(host, user, os.environ["DI_PASSWORD"], cafile)


class ApiError(Exception):
    pass


def call(method, path, body=None, ok=(200, 201, 204)):
    req = urllib.request.Request(f"https://{host}/api{path}", method=method,
                                 data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
    try:
        r = urllib.request.urlopen(req, context=ctx, timeout=60)
        status, raw = r.status, r.read()
    except urllib.error.HTTPError as e:
        status, raw = e.code, e.read()
    if status not in ok:
        raise ApiError(f"{method} {path} failed [{status}]: {raw[:400].decode(errors='replace')}")
    return status, (json.loads(raw) if raw else None)


# 1. Scanner (the Analytic Engine). The datasource needs one.
_, scanners = call("GET", "/scanner/management/list")
sc = [s for s in scanners if s["name"] == scanner_name]
if not sc:
    sys.exit(f"Scanner '{scanner_name}' not found in DI. Install the Analytic Engine first (make ae).")
scanner_id = sc[0]["id"]

# 2. Credential. The portal wants every field encrypted with its public key (hybrid: AES-256-GCM for the text,
#    RSA-OAEP-SHA256 for the base64 text of the AES key; same as the UI). The field is {"type": "encoded", "value": base64(JSON{key, iv, data})}.
_, ek = call("GET", "/credentials/encryption-key")
pub = serialization.load_der_public_key(base64.b64decode(ek["key"]))
b64 = lambda b: base64.b64encode(b).decode()


def enc(text):
    aes, iv = AESGCM.generate_key(256), os.urandom(12)
    wrapped = pub.encrypt(b64(aes).encode(), padding.OAEP(mgf=padding.MGF1(hashes.SHA256()), algorithm=hashes.SHA256(), label=None))
    payload = {"key": b64(wrapped), "iv": b64(iv), "data": b64(AESGCM(aes).encrypt(iv, text.encode(), None))}
    return {"type": "encoded", "value": b64(json.dumps(payload).encode())}


_, lst = call("GET", "/credentials")
found = [c for c in lst["credentials"] if c["name"] == cred_name and c["type"] == "basic"]
if found:
    cred_id = found[0]["id"]
    print(f"Credential '{cred_name}' exists ({cred_id}).")
else:
    _, res = call("POST", "/credentials", {
        "name": cred_name, "description": "Demo PostgreSQL (fake data, lab only)", "type": "basic", "keyMode": "SMK",
        "scannerId": None,
        "credentials": {"login": enc(os.environ["DEMO_PG_USER"]), "password": enc(os.environ["DEMO_PG_PASSWORD"])}})
    cred_id = res if isinstance(res, str) else res.get("id") or res.get("credentialId")
    print(f"Credential '{cred_name}' created ({cred_id}).")

def register(product, conn, name):
    """Create the datasource if it is missing, and link the credential. Idempotent."""
    _, dss = call("GET", "/datasources")
    found = [d for d in dss["datasourceBasicViews"] if d["name"] == name]
    if found:
        ds_id = found[0]["id"]
        print(f"Datasource '{name}' exists ({ds_id}).")
    else:
        _, res = call("POST", "/datasources", {
            "scannerId": scanner_id,
            "resource": {"product": {"name": product, "provider": "ON_PREM"}},
            "connection": conn})
        ds_id = res.get("id") or res.get("datasourceId")
        print(f"Datasource '{name}' created ({ds_id}).")
    _, d = call("GET", f"/datasources/{ds_id}")
    if d.get("credentialId") == cred_id:
        print("Credential is already linked.")
    else:
        call("POST", f"/credentials/{cred_id}/assign/{ds_id}")
        print("Credential linked to the datasource.")


# 3. PostgreSQL datasource + link
try:
    register("POSTGRESQL", {"params": {"host": pg_host, "port": int(pg_port), "Insecure": True, "database": pg_db}},
             f"postgres://{pg_host}:{pg_port}/{pg_db}")
except ApiError as e:
    sys.exit(str(e))

# 4. SMB share datasources + link (same credential). smb_share can be a comma-separated list. An error is only a warning.
if smb:
    smb_host, smb_port, smb_shares = smb
    for smb_share in smb_shares.split(","):
        params = json.loads(os.environ["DEMO_SMB_PARAMS"]) if os.environ.get("DEMO_SMB_PARAMS") else \
            {"host": smb_host, "share": smb_share}
        try:
            _, dss = call("GET", "/datasources")
            # The portal builds the name itself (smb://<host>/<share>). Look for an SMB datasource of this host and share first.
            old = [d for d in dss["datasourceBasicViews"] if smb_host in d["name"] and d["name"].endswith("/" + smb_share)]
            if old:
                print(f"SMB datasource '{old[0]['name']}' exists ({old[0]['id']}).")
                ds_id = old[0]["id"]
                _, d = call("GET", f"/datasources/{ds_id}")
                if d.get("credentialId") != cred_id:
                    call("POST", f"/credentials/{cred_id}/assign/{ds_id}")
                    print("Credential linked to the datasource.")
            else:
                _, res = call("POST", "/datasources", {
                    "scannerId": scanner_id,
                    "resource": {"product": {"name": "SMB", "provider": "ON_PREM"}},
                    "connection": {"params": params}})
                ds_id = res.get("id") or res.get("datasourceId")
                print(f"SMB datasource '{smb_share}' created ({ds_id}).")
                call("POST", f"/credentials/{cred_id}/assign/{ds_id}")
                print("Credential linked to the datasource.")
        except ApiError as e:
            print(f"WARNING: SMB datasource '{smb_share}' not registered. {e}\n"
                  f"  Params used: {json.dumps(params)}. Set DEMO_SMB_PARAMS in the environment to change them, or add it in the DI portal.")
