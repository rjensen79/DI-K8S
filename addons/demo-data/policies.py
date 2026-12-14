#!/usr/bin/env python3
"""Creates demo policies in DI through the portal API. They match the demo data (PostgreSQL, SMB share).
Idempotent: a policy is found by name, then updated (PUT) or created (POST). The prebuilt policies are only activated.
Usage: policies.py <host> <user> <ca-file>      Password: env DI_PASSWORD.  --dry-run prints the JSON only."""
import json, os, sys, urllib.error, urllib.request
sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "analytic-engine"))
from di_login import login

DRY = "--dry-run" in sys.argv
args = [a for a in sys.argv[1:] if not a.startswith("--")]


def el(*items): return {"group": {"logic": "OR", "conditions": [{"field": "EL_DATAELEMENT", "operator": "EQUALS", "value": v} for v in items]}}
def has(*items): return el(*items)                       # any of these data elements
def cat(*items): return {"group": {"logic": "OR", "conditions": [{"field": "EL_DATACATEGORY", "operator": "EQUALS", "value": v} for v in items]}}
def AND(*c): return {"conditions": [{"group": {"logic": "AND", "conditions": list(c)}}]}
def OR(*c): return {"conditions": [{"group": {"logic": "OR", "conditions": list(c)}}]}
def num(field, v): return {"field": field, "operator": "EQUALS_OR_GREATER", "value": v}

YEAR = 31556952000  # ms
# name, description, criticality, frameworks, criteria. Data on the demo: see docs/components/09-demo-data.md
POLICIES = [
    ("Cardholder Data Exposed - PCI-DSS", "Payment card numbers found in files or databases. PCI-DSS limits where card data may be stored. Demo: SMB Finance/payment-cards.csv, PostgreSQL finance.payment_methods, archive.legacy_customers.",
     "CRITICAL", ["PCI-DSS"], OR(has("CC_NUMBER"))),
    ("US Social Security Numbers - SSN", "Social Security numbers found in a data source. SSN is a top identity theft risk (CCPA/CPRA sensitive personal information). Demo: HR, Customers, Health, crm.customers.",
     "HIGH", ["CCPA/CPRA"], OR(has("SOCIAL_SECURITY_NUMBER_EN-US"))),
    ("Protected Health Information - HIPAA", "A person is identified (name or SSN) together with a date of birth. This is the base of PHI. Demo: SMB Health/patients.csv, PostgreSQL health.patients.",
     "CRITICAL", ["HIPAA"], AND(has("FULL_NAME", "SURNAME", "SOCIAL_SECURITY_NUMBER_EN-US"), has("BIRTHDAY"))),
    ("EU and UK Personal Data - GDPR", "UK National Insurance numbers, UK postcodes or UK passport numbers: personal data of EU/UK residents under GDPR. Demo: SMB UK/staff-uk.csv, PostgreSQL eu.customers.",
     "HIGH", ["GDPR"], OR(has("INDIVIDUAL_TAX_ID_EN-GB", "NATIONAL_INSURANCE_NUMBER_EN-GB", "PASSPORT_NUMBER_EN-UK", "POSTCODE_EN-GB"))),
    ("Government ID Documents", "Passport numbers and driver license numbers. Demo: SMB Legal/id-documents.csv, PostgreSQL legal.id_documents.",
     "HIGH", ["GDPR", "CCPA/CPRA"], OR(has("PASSPORT_NUMBER", "DRIVER_LICENSE"))),
    ("Bank Account Numbers - IBAN", "IBAN bank account numbers. Financial data with fraud risk (SOX, NYDFS). Demo: SMB Finance, HR contracts, PostgreSQL finance and eu schemas.",
     "HIGH", ["SOX", "NYDFS"], OR(has("IBAN"))),
    ("Customer Contact Data Bundle", "E-mail, phone and street address together in one object: a full contact profile that can be used for phishing. Demo: SMB Customers and Marketing, PostgreSQL crm.customers.",
     "MEDIUM", ["GDPR", "CCPA/CPRA"], AND(has("EMAIL_ADDRESS"), has("PHONE_NUMBER", "STREET_ADDRESS"))),
    ("Bulk Personal Data - Large Exposure", "An object with 500 or more sensitive values. A leak of this object is a big incident. Demo: SMB customers.csv, employees.csv, payment-cards.csv.",
     "HIGH", ["GDPR"], AND(num("EL_SENSITIVEVALUE", 500), cat("Personal Information", "Financial Information"))),
    ("Stale Customer Payment Data - Archive", "Payment cards or SSN in objects not changed for 3 years. Delete them, or move them to cold storage. Demo: SMB Archive, PostgreSQL archive.legacy_customers.",
     "HIGH", ["PCI-DSS", "GDPR"], AND(has("CC_NUMBER", "SOCIAL_SECURITY_NUMBER_EN-US"), num("EL_NOT_ACCESSED", 3 * YEAR))),
    ("Secrets in Plain Text - Tokens and Keys", "API keys, tokens, and private keys in the clear. Demo: SMB DevOps/deploy.env and id_rsa, IT/config.json, PostgreSQL ops.service_credentials. (Needs the secrets classifier.)",
     "CRITICAL", [], OR(has("PRIVATE_KEY", "API_KEY", "ACCESS_KEY", "ACCESS_SECRET", "TOKEN", "SECRET", "AUTH_TOKEN", "API_TOKEN", "KEY"))),
]
# Prebuilt policies: only set to ACTIVE.
PREBUILT = ["Stale Sensitive Data (Orphaned Data)", "Unclassified Sensitive Data (Missing Label or Owner)", "Exposed Secrets"]

if DRY:
    for n, d, c, f, e in POLICIES: print(json.dumps({"name": n, "description": d, "criticality": c, "applicableFrameworks": f, "executionCriteria": e, "actions": [], "tags": ["demo"], "status": "ACTIVE"}))
    sys.exit(0)

host, user, cafile = args
tok, ctx = login(host, user, os.environ["DI_PASSWORD"], cafile)


def call(method, path, body=None, ok=(200, 201, 204)):
    req = urllib.request.Request(f"https://{host}/api{path}", method=method, data=json.dumps(body).encode() if body is not None else None,
                                 headers={"Authorization": "Bearer " + tok, "Content-Type": "application/json"})
    try:
        r = urllib.request.urlopen(req, context=ctx, timeout=60); status, raw = r.status, r.read()
    except urllib.error.HTTPError as e:
        status, raw = e.code, e.read()
    if status not in ok:
        raise SystemExit(f"{method} {path} failed [{status}]: {raw[:500].decode(errors='replace')}")
    return json.loads(raw) if raw else None


def existing():
    return {v["policy"]["name"] if "policy" in v else v["name"]: (v["policy"] if "policy" in v else v) for v in call("GET", "/policies")}


have = existing()
for n, d, c, f, e in POLICIES:
    body = {"name": n, "description": d, "criticality": c, "applicableFrameworks": f, "executionCriteria": e, "actions": [], "tags": [], "status": "ACTIVE"}
    if n in have:
        call("POST", f"/policies/{have[n]['id']}", {**body, "id": have[n]["id"]}); print(f"updated : {n}")
    else:
        call("POST", "/policies", body); print(f"created : {n}")
have = existing()
for n in PREBUILT:
    if n in have:
        call("POST", f"/policies/{have[n]['id']}/status", {"status": "ACTIVE"}); print(f"activated: {n}")
