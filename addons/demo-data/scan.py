#!/usr/bin/env python3
"""Scans all demo datasources in DI (PostgreSQL + SMB shares), so a new cluster has risk, sensitivity, and policy hits.
Three rounds: (1) STATISTIC: it refreshes the schema list of the datasource (DI keeps the first list, so new PostgreSQL schemas are missed otherwise).
(2) INVENTORY_SCAN ("File Intelligence", SMB shares only): it reads file metadata for the File Intelligence pages. (3) STANDARD_SCAN: it classifies the data. A round starts only when the datasource has no pending or active scan.
Usage: scan.py <host> <user> <ca-file>      Password: env DI_PASSWORD. A failure is a warning only (exit 0)."""
import json, os, sys, time, urllib.error, urllib.request
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "analytic-engine"))
from di_login import login

host, user, cafile = sys.argv[1:4]
tok, ctx = login(host, user, os.environ["DI_PASSWORD"], cafile)
TIMEOUT = int(os.environ.get("DEMO_SCAN_TIMEOUT", "900"))
BUSY, FAILED = ("PENDING", "ACTIVE", "SUSPENDED"), ("FAILED", "CREDENTIAL_FAILED", "CANCELED", "STOPPED")


def call(method, path, body=None):
    req = urllib.request.Request(f"https://{host}/api{path}", method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
    try:
        r = urllib.request.urlopen(req, context=ctx, timeout=60); return json.loads(r.read() or "null")
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"{method} {path} [{e.code}] {e.read()[:200].decode(errors='replace')}")


def scans(ds): return call("GET", f"/scans/datasources/{ds}")["scans"]
def busy(ds): return any(s["status"] in BUSY for s in scans(ds))


def wait_idle(dss):
    end = time.time() + TIMEOUT
    while time.time() < end:
        if not any(busy(i) for i, _ in dss): return True
        time.sleep(5)
    return False


try:
    mine = [(d["id"], d["name"]) for d in call("GET", "/datasources")["datasourceBasicViews"]
            if d["name"].startswith(("postgres://demo-pg-rw.demo-data", "smb://demo-smb.demo-data"))]
    if not mine:
        print("No demo datasources in DI. Scan skipped."); sys.exit(0)
    for kind in ("STATISTIC", "INVENTORY_SCAN", "STANDARD_SCAN"):
        wait_idle(mine)
        ids = {}
        # INVENTORY_SCAN (File Intelligence) is for file shares only.
        targets = [(i, n) for i, n in mine if n.startswith("smb://")] if kind == "INVENTORY_SCAN" else mine
        if not targets: continue
        for i, n in targets:
            ids[i] = call("POST", f"/scans/datasources/{i}/run", {"scanType": kind})["scanId"]
        print(f"{kind}: started {len(ids)} scans ({', '.join(str(v) for v in ids.values())}).")
        if not wait_idle(mine):
            print(f"WARNING: {kind} did not finish in {TIMEOUT} s. It goes on in the background."); break
        for i, n in targets:
            st = next((s["status"] for s in scans(i) if s["scanId"] == ids[i]), "?")
            print(f"  {st:10s} {n}")
            if st in FAILED: print(f"  WARNING: scan {ids[i]} of {n} did not complete.")
except (RuntimeError, urllib.error.URLError) as e:
    print(f"WARNING: demo scan not done. {e}")
