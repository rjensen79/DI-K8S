# 09 Demo data for DI scans (optional)

**Goal:** endpoints with fake sensitive data, so that DI can connect and scan them.

## Design
- `make demo-data` runs `addons/demo-data/install.sh`. It runs every `<name>/install.sh` in that folder. `ONLY=<name>` selects one.
- One folder is one endpoint. It must be idempotent, use namespace `demo-data`, and print how to connect.
- `make demo-data-delete` deletes namespace `demo-data`.
- Part of `make deploy` (step 7). Set `DEMO_DATA_ENABLED=false` in `.env` to skip it. `make demo-data` runs the same step alone. Credentials are `pureuser` / `pureuser` on purpose (lab only, fake data).
- After the endpoints, `install.sh` runs `register-di.sh`. It registers the PostgreSQL in DI through the portal API (see below). It skips with a note if DI is missing or `AE_ENABLED=false` (a datasource needs a scanner).
- `make demo-data-delete` removes the namespace only. The credential and datasource stay in the portal: the API has no datasource delete.

## Registration in DI (`register-di.py`)
All calls are under `/api` with the Bearer token of the Keycloak realm admin (same login as component 10). It is idempotent: it finds items by name and connection.
1. `GET /scanner/management/list`: find the scanner `AE_DEPLOYMENT_NAME`.
2. Credential: `GET /credentials`, else `POST /credentials` with `{name, description, type: "basic", keyMode: "SMK", scannerId: null, credentials: {login, password}}`.
   Each field is `{"type": "encoded", "value": base64(JSON{key, iv, data})}`. This is the same hybrid scheme as the UI: AES-256-GCM (12 byte IV) for the text, and RSA-OAEP-SHA256 (public key from `GET /credentials/encryption-key`) for the **base64 text** of the AES key. The script needs the Python package `cryptography` (in `helm/di-postrender/requirements.txt`).
3. Datasource: `GET /datasources`, else `POST /datasources` with `{scannerId, resource: {product: {name: "POSTGRESQL", provider: "ON_PREM"}}, connection: {params: {host, port, Insecure: true, database}}}`. `POST /datasources/validate` checks for a duplicate without creating.
4. Link: `POST /credentials/{credentialId}/assign/{datasourceId}`.
- The portal publishes no OpenAPI. We got the shapes from the portal jar (`/v5-dc-portal/app.jar`) and the frontend bundle.
- Other credential endpoints: `GET /credentials/types`, `PATCH` and `DELETE /credentials/{id}`, `POST /credentials/keys/rotate`, `/keys/rotate-master-key`. The API has no datasource DELETE.
- Tested (2026-12-14): fresh create, re-run (nothing changes), and delete then recreate of `pureuser`. A STATISTIC scan (`POST /scans/datasources/{id}/run` with `{"scanType":"STATISTIC"}`) with the API-made credential completed at 100%.

## Endpoint: postgres
- CloudNativePG cluster `demo-pg` (1 instance, PostgreSQL 17.12, 5 Gi on `local-path`), database `demo`, owner `pureuser`. It uses the operator from component 03.
- Service `demo-pg-rw.demo-data:5432`. NodePort `demo-pg-ext` on 30432 for access from outside.
- Seed: Job `demo-seed` runs `seed.sql` (ConfigMap `demo-seed`). The SQL skips itself when schema `crm` exists. The data is the same on every run (`setseed`).
- Schemas and rows: `crm` customers 5000 and support_tickets about 3000; `hr` employees 500; `health` patients 2000 and visits about 4000; `finance` payment_methods 3000; `shop` products 200 and orders 15000.
- Sensitive types: name, e-mail, phone, US SSN, date of birth, address, IP address, credit card (Luhn valid, VISA/MASTERCARD/DISCOVER), IBAN (valid check digits), ICD-10 diagnosis, medication, insurance number, salary, and PII in free text (tickets, visit notes).
- Tested in a local PostgreSQL 17 container: all cards pass Luhn, all IBANs pass the mod-97 check, a second run skips. Deployed on the live cluster by the user, who reported that it works.
- Open: Plain (non-SSL) connections are not tested. Add the result and the DI connector settings after the first scan.

## Endpoint: smb
- Samba (`ghcr.io/servercontainers/samba`, SMB share `share`, user `pureuser` / `pureuser`). Deployment `demo-smb`, Service `demo-smb.demo-data:445`, NodePort `demo-smb-ext` on 30445. Data is on a 2 Gi `local-path` volume.
- Seed: Job `demo-smb-seed` runs `gen_files.py` (ConfigMap `demo-smb-gen`) in a Python image. It writes about 50 files (CSV, TXT, JSON) with a fixed seed.
- Folders: `HR` (500 employees with SSN, salary; contracts), `Finance` (1000 valid cards and IBANs, payment log), `Customers` (2000 customers, support mails with PII in text), `Health` (800 patients with ICD-10, visit notes), `IT` (passwords, AWS keys, DB password).
- Registered in DI with the same credential `pureuser` (product `SMB`, provider `ON_PREM`). An SMB error is a warning only.
- Tested (2026-12-14): `gen_files.py` runs, all cards pass Luhn, all IBANs pass mod-97. Deployed on the live cluster: the Samba pod runs, `smbclient` lists the folders as `pureuser`, and the Job wrote 48 files.
- DI accepted the datasource with product `SMB` and params `{host, share}` (the UI form has only Host and Share, no port). The credential `pureuser` is linked. If the portal refuses the params in another DI version, the script prints a warning. Set `DEMO_SMB_PARAMS` (JSON) to change them.
- Open: no scan of the share is run yet.

## Ideas for more endpoints
MySQL, an S3 bucket (MinIO) with files that hold PII, a MongoDB. Add each as a new folder.
