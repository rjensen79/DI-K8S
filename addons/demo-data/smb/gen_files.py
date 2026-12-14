#!/usr/bin/env python3
"""Writes fake files with sensitive data into the SMB share. Same result on every run (fixed seed).
All values are random. No real person is in the data. Usage: gen_files.py <target-dir>"""
import csv, json, os, random, sys
root = sys.argv[1]
R = random.Random(42)
FIRST = "James Mary Robert Patricia John Jennifer Michael Linda David Elizabeth William Barbara Anna Peter Sofia Lars Emma Noah Olivia".split()
LAST = "Smith Johnson Williams Brown Jones Garcia Miller Davis Wilson Moore Taylor Anderson Jensen Hansen Nielsen Larsen".split()
STREET = "Main Oak Pine Maple Cedar Elm Washington Lake Hill Park".split()
CITY = [("Springfield", "IL"), ("Austin", "TX"), ("Denver", "CO"), ("Portland", "OR"), ("Boston", "MA"), ("Miami", "FL")]
DIAG = [("E11.9", "Type 2 diabetes"), ("I10", "Hypertension"), ("J45.909", "Asthma"), ("F32.9", "Depression"), ("M54.5", "Low back pain")]


def name(): return f"{R.choice(FIRST)} {R.choice(LAST)}"
def ssn(): return f"{R.randint(100, 665)}-{R.randint(10, 99)}-{R.randint(1000, 9999)}"
def phone(): return f"({R.randint(201, 989)}) {R.randint(200, 999)}-{R.randint(1000, 9999)}"
def dob(): return f"{R.randint(1950, 2002)}-{R.randint(1, 12):02d}-{R.randint(1, 28):02d}"
def addr():
    c = R.choice(CITY); return f"{R.randint(1, 9999)} {R.choice(STREET)} St, {c[0]}, {c[1]} {R.randint(10000, 99999)}"
def email(n): return n.lower().replace(" ", ".") + f"@example-{R.choice(['mail', 'corp', 'bank'])}.com"
def luhn(prefix, length=16):
    d = [int(c) for c in prefix] + [R.randint(0, 9) for _ in range(length - len(prefix) - 1)]
    s = 0
    for i, x in enumerate(reversed(d)):
        if i % 2 == 0:
            x *= 2; x -= 9 if x > 9 else 0
        s += x
    return "".join(map(str, d)) + str((10 - s % 10) % 10)
def card(): return luhn(R.choice(["4", "51", "55", "6011"]))
def iban():
    bban = "".join(str(R.randint(0, 9)) for _ in range(18))
    n = int(bban + "131400")  # GB = 1611 ; use DE = 131400
    return f"DE{98 - n % 97:02d}{bban}"
def put(path, text):
    p = os.path.join(root, path); os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "w", newline="").write(text)
def table(path, header, rows):
    p = os.path.join(root, path); os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", newline="") as f:
        w = csv.writer(f); w.writerow(header); w.writerows(rows)

# HR
table("HR/employees.csv", ["id", "name", "email", "phone", "ssn", "dob", "address", "salary_usd"],
      [(i, n := name(), email(n), phone(), ssn(), dob(), addr(), R.randint(40, 190) * 1000) for i in range(1, 501)])
for i in range(1, 11):
    n = name()
    put(f"HR/contracts/employment-contract-{i:02d}.txt",
        f"EMPLOYMENT AGREEMENT\n\nEmployee: {n}\nSSN: {ssn()}\nDate of birth: {dob()}\nAddress: {addr()}\n"
        f"Phone: {phone()}\nAnnual salary: USD {R.randint(40, 190) * 1000}\nBank account (IBAN): {iban()}\n\n"
        "This agreement is confidential.\n")
# Finance
table("Finance/payment-cards.csv", ["customer", "card_number", "expiry", "cvv", "iban"],
      [(name(), card(), f"{R.randint(1, 12):02d}/{R.randint(27, 31)}", R.randint(100, 999), iban()) for _ in range(1000)])
put("Finance/invoices/payments-log.txt", "".join(
    f"2026-{R.randint(1, 12):02d}-{R.randint(1, 28):02d} PAYMENT {name()} card {card()} IBAN {iban()} USD {R.randint(10, 9000)}.{R.randint(0, 99):02d}\n" for _ in range(400)))
# Customers
table("Customers/customers.csv", ["id", "name", "email", "phone", "dob", "address", "ip_address"],
      [(i, n := name(), email(n), phone(), dob(), addr(), f"{R.randint(11, 223)}.{R.randint(0, 255)}.{R.randint(0, 255)}.{R.randint(1, 254)}") for i in range(1, 2001)])
for i in range(1, 21):
    n = name()
    put(f"Customers/support-mails/mail-{i:03d}.txt",
        # No mail headers (From:/To:/Subject:/Date:): the DI content processor detects message/rfc822 and then fails with
        # "Email content is not recognized". A ticket layout is read as plain text. No R call changes, so other files stay the same.
        f"SUPPORT TICKET {i:03d}\nCustomer e-mail: {email(n)}\nQueue: support\nTopic: Problem with my order\n\n"
        f"Hello, I am {n}. My card {card()} was charged twice. Please call me on {phone()}.\n"
        f"My address is {addr()}. My SSN for the refund form is {ssn()}.\n")
# Health
rows = []
for i in range(1, 801):
    d = R.choice(DIAG)
    rows.append((i, name(), dob(), ssn(), f"INS-{R.randint(10000000, 99999999)}", d[0], d[1]))
table("Health/patients.csv", ["id", "name", "dob", "ssn", "insurance_no", "icd10", "diagnosis"], rows)
for i in range(1, 11):
    n, d = name(), R.choice(DIAG)
    put(f"Health/visit-notes/visit-{i:03d}.txt",
        f"Patient: {n}  DOB: {dob()}  SSN: {ssn()}\nDiagnosis: {d[1]} ({d[0]})\n"
        f"Notes: Patient reports symptoms for {R.randint(2, 30)} days. Contact {phone()}.\n")
# IT secrets
put("IT/passwords.txt", "".join(f"{s}: user={u} password={p}\n" for s, u, p in [
    ("vpn", "admin", "Winter2026!"), ("erp", "svc_erp", "Pa55w0rd#1"), ("backup", "root", "Sup3rS3cret!")]))
put("IT/config.json", json.dumps({"db": {"host": "db01.example.com", "user": "app", "password": "S3cr3t-Db-Pass"},
                                    "aws_access_key_id": "AKIAIOSFODNN7EXAMPLE",
                                    "aws_secret_access_key": "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY"}, indent=2))
# ---- Extra demo data (own random generator: the files above stay the same) ----
R = random.Random(2026)
import string, time
def rid(n, chars=string.ascii_letters + string.digits): return "".join(R.choice(chars) for _ in range(n))
def ni():  # UK National Insurance number: 2 letters, 6 digits, A-D
    return R.choice("ABCEGHJKLMNPRSTWXYZ") + R.choice("ABCEGHJKLMNPRSTWXYZ") + f"{R.randint(0, 999999):06d}" + R.choice("ABCD")
def ukpost(): return f"{R.choice(['SW', 'EC', 'M', 'B', 'LS', 'EH'])}{R.randint(1, 20)} {R.randint(1, 9)}{R.choice('ABDEFGHJLNPQRSTUWXYZ')}{R.choice('ABDEFGHJLNPQRSTUWXYZ')}"
def old(path, year):  # set modified and access time to an old date (for the stale data policy)
    t = time.mktime((year, R.randint(1, 12), R.randint(1, 28), 12, 0, 0, 0, 0, -1)); os.utime(os.path.join(root, path), (t, t))
# Legal: ID documents (US passport, driver license)
table("Legal/id-documents.csv", ["name", "dob", "passport_no", "driver_license", "state", "address"],
      [(name(), dob(), f"{R.randint(100000000, 999999999)}", f"{R.choice(string.ascii_uppercase)}{R.randint(1000000, 9999999)}", R.choice(CITY)[1], addr()) for _ in range(300)])
# Marketing: leads with e-mail, phone, ZIP code (contact data, low risk but a GDPR/CCPA topic)
table("Marketing/leads.csv", ["name", "email", "phone", "street", "zip", "campaign"],
      [(n := name(), email(n), phone(), f"{R.randint(1, 9999)} {R.choice(STREET)} Ave", f"{R.randint(10000, 99999)}", R.choice(["spring", "summer", "black-friday"])) for _ in range(1500)])
# UK: GDPR data (NI number, UK postcode, UK phone)
table("UK/staff-uk.csv", ["name", "email", "ni_number", "postcode", "dob", "salary_gbp"],
      [(n := name(), email(n), ni(), ukpost(), dob(), R.randint(25, 120) * 1000) for _ in range(400)])
# DevOps: secrets in plain text (fake values, right format)
put("DevOps/deploy.env", "".join(f"{k}={v}\n" for k, v in [
    ("GITHUB_TOKEN", "ghp_" + rid(36)), ("SLACK_BOT_TOKEN", f"xoxb-{R.randint(10**11, 10**12)}-{R.randint(10**11, 10**12)}-{rid(24)}"),
    ("AWS_ACCESS_KEY_ID", "AKIA" + rid(16, string.ascii_uppercase + string.digits)), ("AWS_SECRET_ACCESS_KEY", rid(40)),
    ("STRIPE_API_KEY", "sk_live_" + rid(24)), ("DB_PASSWORD", "Pr0d-" + rid(12))]))
put("DevOps/id_rsa", "-----BEGIN RSA PRIVATE KEY-----\n" + "".join(rid(64, string.ascii_letters + string.digits + "+/") + "\n" for _ in range(25)) + "-----END RSA PRIVATE KEY-----\n")
# Archive: old files with PII (modified 2016-2019). They are stale data.
for i in range(1, 16):
    n = name(); f = f"Archive/2018-customers/customer-{i:03d}.txt"
    put(f, f"Customer record\nName: {n}\nEmail: {email(n)}\nSSN: {ssn()}\nCard: {card()}\nDOB: {dob()}\n"); old(f, R.randint(2016, 2019))
table("Archive/legacy-payroll-2017.csv", ["name", "ssn", "iban", "salary_usd"], [(name(), ssn(), iban(), R.randint(30, 150) * 1000) for _ in range(300)])
old("Archive/legacy-payroll-2017.csv", 2017)
put("README.txt", "Demo file share. All data is fake and random. Lab use only.\n")
print("files written:", sum(len(f) for _, _, f in os.walk(root)))
