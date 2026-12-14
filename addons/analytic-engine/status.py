#!/usr/bin/env python3
"""Print the status of the DI deployment(s) from the portal API. Exit 0 if the named deployment is ONLINE.
Usage: status.py <host> <user> <ca-file> <deployment-name>      (password: env DI_PASSWORD)"""
import json, os, sys, urllib.request
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from di_login import login

host, user, cafile, name = sys.argv[1:5]
tok, ctx = login(host, user, os.environ["DI_PASSWORD"], cafile)
req = urllib.request.Request(f"https://{host}/api/scanner/management/list", headers={"Authorization": "Bearer " + tok})
rows = [d for d in json.load(urllib.request.urlopen(req, context=ctx, timeout=30)) if d["name"] == name]
print(rows[0]["status"] if rows else "MISSING")
sys.exit(0 if rows and rows[0]["status"] == "ONLINE" else 1)
