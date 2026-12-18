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
- Folders: `HR` (500 employees with SSN, salary; contracts), `Finance` (1000 valid cards and IBANs, payment log), `Customers` (2000 customers, support tickets with PII in text), `Health` (800 patients with ICD-10, visit notes), `IT` (passwords, AWS keys, DB password).
- Registered in DI with the same credential `pureuser` (product `SMB`, provider `ON_PREM`). An SMB error is a warning only.
- Tested (2026-12-14): `gen_files.py` runs, all cards pass Luhn, all IBANs pass mod-97. Deployed on the live cluster: the Samba pod runs, `smbclient` lists the folders as `pureuser`, and the Job wrote 48 files.
- DI accepted the datasource with product `SMB` and params `{host, share}` (the UI form has only Host and Share, no port). The credential `pureuser` is linked. If the portal refuses the params in another DI version, the script prints a warning. Set `DEMO_SMB_PARAMS` (JSON) to change them.
- File Intelligence: the deploy runs an `INVENTORY_SCAN` on each SMB share. It needs `DI_SUBSCRIPTION_TIER` (see component 06). Not yet tested on the live cluster.

## Scans in the deploy
- `scan.sh` / `scan.py` (last step of `install.sh`): for all datasources named `postgres://demo-pg-rw.demo-data...` or `smb://demo-smb.demo-data...` it runs a STATISTIC scan, waits, then an INVENTORY_SCAN ("File Intelligence", SMB shares only), waits, then a STANDARD scan, and waits (`DEMO_SCAN_TIMEOUT`, default 900 s per round). It gives the state of the first cluster: risk, sensitivity, policy hits. A failure is a warning only. `DEMO_SCAN_ENABLED=false` skips it.
- A fresh `make deploy` makes: PostgreSQL (9 schemas + public), SMB shares `share`, `public`, `projects`, `backup`, 13 active policies, scans.

## Extra SMB shares with different risk
- Same Samba pod, new 1 Gi volume `demo-smb-extra` mounted at `/shares/extra`. Seed: `gen_shares.py` (seed 7, same Job as `gen_files.py`), 43 files.
- `public` (LOW): brochures, FAQ, price list, press releases. No personal data. Samba: guest ok, read only.
- `projects` (MEDIUM): project plans, contacts.csv and meeting notes with business names, work e-mail and phone. Samba: `valid users = pureuser`.
- `backup` (CRITICAL): customers-full-export.csv (2000 rows: SSN, card, CVV, IBAN), SQL dump with patients, `.env` and `server.pem`. Samba: guest ok, writable.
- `register-di.py` now takes a comma-separated share list and registers one datasource per share (match by name suffix `/<share>`).
- The share was first named `exposed-backup`. The Samba image splits the env var name at a hyphen (it made a volume `-backup`), so the share did not exist and DI failed with "Network Name Not Found". Use share names without hyphens. DI keeps the old failed datasource `exposed-backup` (id 5), because the API cannot delete a datasource.
- Open: deployed 2026-12-14, `public` and `projects` scanned. Guest access is set in the Samba share config but not tested (the global `map to guest` setting is the image default). DI may not rate the risk by guest access; the risk comes from the data.

## Extra data and policies (2026-12-14)
- PostgreSQL: `seed-extra.sql` (second psql call in Job `demo-seed`, guard: schema `eu`). Schemas `eu` (1500 UK customers: NI number, UK postcode, IBAN), `legal` (800: passport, driver license, ZIP), `ops` (150 rows with fake API keys, AWS keys, GitHub tokens), `archive` (1200 old customers with SSN and card). Tested in a PostgreSQL 17 container, incl. a second run.
- SMB: `gen_files.py` has a second random generator (seed 2026), so the old files do not change. New folders: `Legal`, `Marketing`, `UK`, `DevOps` (deploy.env, id_rsa), `Archive` (files with mtime 2016-2019).
- Policies: `policies.py` (called by `policies.sh`, last step of `install.sh`) makes 10 policies through `POST /api/policies` (update: `POST /api/policies/{id}`, status: `POST /api/policies/{id}/status` with `{status}`; PUT and PATCH are not supported), then sets the 3 prebuilt policies to ACTIVE. A policy name may hold only letters, digits, spaces, hyphens, and underscores. Rule format: `executionCriteria.conditions[].group{logic, conditions[{field, operator, value}]}`. Fields used: `EL_DATAELEMENT`, `EL_DATACATEGORY`, `EL_SENSITIVEVALUE`, `EL_NOT_ACCESSED` (ms).
- Detected data elements before the change: BIRTHDAY, CC_EXPIRES, CC_NUMBER, EMAIL_ADDRESS, FULL_NAME, GIVEN_NAME, IBAN, PHONE_NUMBER, SOCIAL_SECURITY_NUMBER_EN-US, STREET_ADDRESS, SURNAME. DI has no classifier for ICD-10 or medication, so the HIPAA policy uses name/SSN plus date of birth.
- Tested on the live DI (2026-12-14): create, update (second run), and activate work. The API accepts `applicableFrameworks` such as `PCI-DSS`. Data is loaded on both endpoints.
- Scans (2026-12-14): a STANDARD scan after the data change did not see the new PostgreSQL schemas (DI keeps the schema list from earlier). A STATISTIC scan (`POST /scans/datasources/{id}/run`, `{"scanType":"STATISTIC"}`) refreshes it. Then a STANDARD scan covers all 10 schemas. Do this after you add a schema.
- Detected element names are `PASSPORT_NUMBER` and `DRIVER_LICENSE` (no locale suffix), `ZIP_CODE_EN-US`, `NATIONAL_INSURANCE_NUMBER_EN-GB`, `POSTCODE_EN-GB`. Policy hits after the scans: SSN 43, PCI 20, IBAN 18, HIPAA 26, bulk data 20, stale payment 16, contact bundle 10, GDPR 2, secrets 0.
- Secrets (2026-12-14, tested): the DEFAULT scan policy has `classifierSettings: null`. The scan policy accepts `{"type":"CUSTOM","classifiers":[ids incl. SECRETS_CLASSIFIER]}` (`POST /api/scan-policies/{id}`; PUT is not supported). A scan with it still found no secrets: the content processor logs `Found: 0 PIIs` for .env and .pem files, also for a real RSA key, an AWS key pair, and a JWT. So the secrets classifier does not run in this setup. We restored the DEFAULT scan policy after the test.
- Open: DI detects no secrets (`IT/`, `DevOps/`, `backup` share, PostgreSQL `ops`). Both secrets policies ("Secrets in Plain Text - Tokens and Keys" and the prebuilt "Exposed Secrets") have 0 hits. A CUSTOM scan policy with `SECRETS_CLASSIFIER` does not help. Find out why the classifier does not run.
- Fixed (2026-12-14): the content processor rejected the 20 files `Customers/support-mails/mail-*.txt` ("The email file could not be processed", HTTP 500), because the `From:`/`To:`/`Subject:` lines look like e-mail. `gen_files.py` now writes support tickets without mail headers. The scan has 0 parse errors and DI classifies the files.

## Ideas for more endpoints
MySQL, an S3 bucket (MinIO) with files that hold PII, a MongoDB. Add each as a new folder.
