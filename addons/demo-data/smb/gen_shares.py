#!/usr/bin/env python3
"""Writes the extra SMB shares with different risk. Same result on every run (fixed seed). All values are random and fake.
  public          LOW      company brochures, FAQ, price list, press releases. No personal data. Guests may read.
  projects        MEDIUM   project plans and meeting notes with business contacts (name, work e-mail, phone). Login needed.
  backup  CRITICAL cards, SSN, IBAN, health data, DB dump, secrets. Open to guests with write access (worst case).
Usage: gen_shares.py <target-dir>   (makes <target-dir>/public, projects, backup)"""
import csv, json, os, random, string, sys
root = sys.argv[1]
R = random.Random(7)
FIRST = "James Mary Robert Patricia John Jennifer Michael Linda David Elizabeth William Barbara Anna Peter Sofia Lars Emma Noah Olivia".split()
LAST = "Smith Johnson Williams Brown Jones Garcia Miller Davis Wilson Moore Taylor Anderson Jensen Hansen Nielsen Larsen".split()
def name(): return f"{R.choice(FIRST)} {R.choice(LAST)}"
def work_mail(n): return n.lower().replace(" ", ".") + "@example-corp.com"
def phone(): return f"+1-{R.randint(201, 989)}-555-{R.randint(1000, 9999)}"
def ssn(): return f"{R.randint(100, 665)}-{R.randint(10, 99)}-{R.randint(1000, 9999)}"
def rid(n, chars=string.ascii_letters + string.digits): return "".join(R.choice(chars) for _ in range(n))
def luhn(prefix, length=16):
    d = [int(c) for c in prefix] + [R.randint(0, 9) for _ in range(length - len(prefix) - 1)]
    s = 0
    for i, x in enumerate(reversed(d)):
        if i % 2 == 0:
            x *= 2; x -= 9 if x > 9 else 0
        s += x
    return "".join(map(str, d)) + str((10 - s % 10) % 10)
def iban():
    bban = "".join(str(R.randint(0, 9)) for _ in range(18))
    return f"DE{98 - int(bban + '131400') % 97:02d}{bban}"
def put(share, path, text):
    p = os.path.join(root, share, path); os.makedirs(os.path.dirname(p), exist_ok=True); open(p, "w", newline="").write(text)
def table(share, path, header, rows):
    p = os.path.join(root, share, path); os.makedirs(os.path.dirname(p), exist_ok=True)
    with open(p, "w", newline="") as f:
        w = csv.writer(f); w.writerow(header); w.writerows(rows)

# ---- public (LOW): no personal data ----
LOREM = "Our solutions help teams to store, protect, and use their data. Read the product sheet for details about features, sizes, and support plans. "
for i in range(1, 13):
    put("public", f"brochures/product-sheet-{i:02d}.txt", f"PRODUCT SHEET {i:02d}\n\n" + LOREM * R.randint(5, 15))
put("public", "faq.txt", "FAQ\n\nQ: How do I reset my password?\nA: Use the link on the login page.\nQ: Where is the support desk?\nA: See the contact page.\n")
table("public", "price-list.csv", ["sku", "product", "price_usd"], [(f"SKU-{i:04d}", f"Product {i}", R.randint(10, 5000)) for i in range(1, 80)])
for i in range(1, 6):
    put("public", f"press/release-{i}.txt", f"PRESS RELEASE {i}\n\nThe company announces a new product line. Contact: press@example-corp.com\n")

# ---- projects (MEDIUM): business contacts only ----
for i in range(1, 11):
    people = [name() for _ in range(4)]
    put("projects", f"plans/project-{i:02d}.txt", f"PROJECT {i:02d} PLAN\nOwner: {people[0]} ({work_mail(people[0])}, {phone()})\n"
        f"Team: {', '.join(people[1:])}\nMilestones: design {R.randint(1, 12)}/2027, build {R.randint(1, 12)}/2027\nBudget: USD {R.randint(10, 500) * 1000}\n")
table("projects", "contacts.csv", ["name", "work_email", "work_phone", "department"],
      [(n := name(), work_mail(n), phone(), R.choice(["Sales", "Support", "R&D", "Legal"])) for _ in range(250)])
for i in range(1, 9):
    put("projects", f"meetings/notes-{i:02d}.txt", f"Meeting notes {i:02d}\nAttendees: {name()}, {name()}, {name()}\nDecision: continue with plan. Next call {phone()}.\n")

# ---- backup (CRITICAL): worst case ----
table("backup", "customers-full-export.csv", ["name", "ssn", "card_number", "cvv", "iban", "email"],
      [(n := name(), ssn(), luhn(R.choice(["4", "51", "55"])), R.randint(100, 999), iban(), work_mail(n)) for _ in range(2000)])
sql = "-- full database dump (fake)\n" + "".join(
    f"INSERT INTO patients VALUES ({i}, '{name()}', '{ssn()}', '{R.randint(1950, 2002)}-{R.randint(1, 12):02d}-{R.randint(1, 28):02d}', 'E11.9');\n" for i in range(1, 600))
put("backup", "db-dump-2026-12.sql", sql)
put("backup", "keys/.env", "".join(f"{k}={v}\n" for k, v in [
    ("AWS_ACCESS_KEY_ID", "AKIA" + rid(16, string.ascii_uppercase + string.digits)), ("AWS_SECRET_ACCESS_KEY", rid(40)),
    ("GITHUB_TOKEN", "ghp_" + rid(36)), ("DB_PASSWORD", "Pr0d-" + rid(12))]))
put("backup", "keys/server.pem", "-----BEGIN RSA PRIVATE KEY-----\n" + "".join(rid(64, string.ascii_letters + string.digits + "+/") + "\n" for _ in range(25)) + "-----END RSA PRIVATE KEY-----\n")
put("backup", "README.txt", "Backup copy. Do not delete. Everyone can read and write here.\n")
print("extra share files written:", sum(len(f) for _, _, f in os.walk(root)))
