# 09 Demo data for DI scans (optional)

**Goal:** endpoints with fake sensitive data, so that DI can connect and scan them.

## Design
- `make demo-data` runs `addons/demo-data/install.sh`. It runs every `<name>/install.sh` in that folder. `ONLY=<name>` selects one.
- One folder is one endpoint. It must be idempotent, use namespace `demo-data`, and print how to connect.
- `make demo-data-delete` deletes namespace `demo-data`.
- Not part of `make deploy`. Credentials are `pureuser` / `pureuser` on purpose (lab only, fake data).

## Endpoint: postgres
- CloudNativePG cluster `demo-pg` (1 instance, PostgreSQL 17.12, 5 Gi on `local-path`), database `demo`, owner `pureuser`. It uses the operator from component 03.
- Service `demo-pg-rw.demo-data:5432`. NodePort `demo-pg-ext` on 30432 for access from outside.
- Seed: Job `demo-seed` runs `seed.sql` (ConfigMap `demo-seed`). The SQL skips itself when schema `crm` exists. The data is the same on every run (`setseed`).
- Schemas and rows: `crm` customers 5000 and support_tickets about 3000; `hr` employees 500; `health` patients 2000 and visits about 4000; `finance` payment_methods 3000; `shop` products 200 and orders 15000.
- Sensitive types: name, e-mail, phone, US SSN, date of birth, address, IP address, credit card (Luhn valid, VISA/MASTERCARD/DISCOVER), IBAN (valid check digits), ICD-10 diagnosis, medication, insurance number, salary, and PII in free text (tickets, visit notes).
- Tested in a local PostgreSQL 17 container: all cards pass Luhn, all IBANs pass the mod-97 check, a second run skips. Deployed on the live cluster by the user, who reported that it works.
- Open: the DI scan result is not recorded here. Plain (non-SSL) connections are not tested. Add the result and the DI connector settings after the first scan.

## Ideas for more endpoints
MySQL, an S3 bucket (MinIO) with files that hold PII, an SMB or NFS share, a MongoDB. Add each as a new folder.
