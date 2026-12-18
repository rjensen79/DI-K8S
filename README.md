# DI-K8S: Data Intelligence on vanilla Kubernetes

This repo builds a Kubernetes cluster on vSphere. It then installs Everpure Data Intelligence (DI) 5.2.0 on it.
You fill in one file (`.env`). You run one command (`make deploy`). At the end, you get a table with the URLs, user names, and passwords.

The pictures below show the DI web UI after `make deploy`, with the demo data and after the scans.

![DI dashboard](docs/images/di-01-dashboard.png)

*The dashboard shows the sensitive objects and the 5 data sources with the highest risk.*

![DI data sources](docs/images/di-02-data-sources.png)

*The data source list shows the PostgreSQL database and the 4 SMB shares with their risk and sensitivity.*

![DI backup share](docs/images/di-03-backup-share.png)

*The `backup` share has critical sensitivity. It holds card numbers, IBANs, and SSNs.*

![DI public share](docs/images/di-04-public-share.png)

*The `public` share has low risk and low sensitivity. It holds only e-mail addresses.*

![DI file data elements](docs/images/di-05-file-data-elements.png)

*The file `customers-full-export.csv` on the `backup` share, with the data elements that DI found.*

![DI policies](docs/images/di-06-policies.png)

*The policy list shows the criticality, the frameworks, and the hits of each policy.*

![DI policy events](docs/images/di-07-policy-events.png)

*The event list shows the policy violations for each file or table.*

![DI PostgreSQL data source](docs/images/di-08-postgresql.png)

*The PostgreSQL data source shows the risk and sensitivity of each schema.*

## What you get

- A kubeadm cluster. By default (`SINGLE_NODE=true`) it is one VM (8 vCPU, 32 GB) for master and worker. With `SINGLE_NODE=false` it is 1 master (4 vCPU, 8 GB) and 1 worker (8 vCPU, 32 GB). You can change the sizes.
- Add-ons: local-path storage, cert-manager (own CA), metrics-server, Traefik ingress.
- PostgreSQL 17 (CloudNativePG) with SSL.
- DI with Keycloak login. The AI features are off.
- The Analytic Engine ("cluster scanner"), so that DI can scan.
- Demo endpoints with fake data (PostgreSQL, SMB share), registered in DI.
- A DI API key and an MCP config, so that Claude can ask DI for data (see "MCP server").
- A hostname of the form `di.<worker-ip>.nip.io`. You need no DNS entry.

Time: about 11 to 12 minutes for a new cluster.

## What you must get first (the to-do list)

### 1. Tools on your computer (macOS or Linux)

On macOS, run `make tools` (or `brew bundle`). It installs all tools in the table, except `px-deploy`. The list is in `Brewfile`.

| Tool | Note |
|---|---|
| `make`, `curl`, `jq`, `python3`, `openssl` | Standard tools |
| `kubectl` | Any recent version |
| `helm` | Version 4 or newer |
| Docker | Must be running |
| `px-deploy` | See step 2 |

### 2. Install px-deploy (one time)

px-deploy creates the VMs. Run the installer:

```bash
curl https://raw.githubusercontent.com/PureStorage-OpenConnect/px-deploy/master/install.sh | bash
```

This makes the Docker image `px-deploy` and the folder `~/.px-deploy`.
Then make the VM template in vSphere (one time per vCenter):

```bash
px-deploy vsphere-init
```

If the template exists already, skip this step. Ask your vSphere admin for its name.

### 3. Get the vSphere values from your vSphere admin

Ask for these values:

| Value | `.env` variable |
|---|---|
| vCenter host name | `VSPHERE_HOST` |
| User name and password (can create VMs) | `VSPHERE_USER`, `VSPHERE_PASSWORD` |
| Datacenter | `VSPHERE_DATACENTER` |
| Cluster or host (compute resource) | `VSPHERE_COMPUTE_RESOURCE` |
| Resource pool | `VSPHERE_RESOURCE_POOL` |
| Datastore (SSD) | `VSPHERE_DATASTORE` |
| Network (must give DHCP addresses) | `VSPHERE_NETWORK` |
| Name of the VM template | `VSPHERE_TEMPLATE` |

The VMs need DHCP and access to the internet. The browser must reach port 443 on the worker VM.

### 4. Get the registry credentials

Ask your Everpure contact for a user name and password for the registry `repo-docker.1touch.io`.
Also ask for the DI brand name. The default is `edi`.

### 5. Clone the repo and make your `.env`

```bash
git clone git@github.com:rjensen79/DI-K8S.git
cd DI-K8S
cp .env-template .env
chmod 600 .env
```

Open `.env` in an editor. Replace each `YOUR_...` value. The file explains every variable.
`.env` is in `.gitignore`. Never commit it.

> Write passwords as they are. Do not add quotes. A `$` sign in a password is allowed.

### 6. Check the setup

```bash
make preflight
```

This command only reads. It checks these items:
- Tools: Helm 4, Python 3.9 with venv and pip, Docker, and the other tools.
- `.env`: all required values.
- Resources: worker and master size (minimum 4 vCPU / 16 GB worker, recommended 8 / 32), free disk on this machine, and the size of an existing cluster.
- vCenter: login, datacenter, datastore, network, resource pool, and free space on the datastore.
- Network: the sites that the add-ons download from, the registry login, and the chart version.

Fix each `FAIL` line. A `WARN` line means that `make deploy` can run, but it may be slow or fail. Read the text under each `WARN` line.
When you see `READY` (or `READY WITH n WARNING(S)`), go to the next step.

## Deploy

```bash
make deploy
```

If the DI install (phase 5) fails, `make deploy` runs `scripts/diagnose.sh`. It prints the pods, the reason for each pod that is not ready (for example `OOMKilled` or a failed probe), the previous logs, the events, and the node load. It then gives advice. You can run it by hand: `scripts/diagnose.sh [namespace]`. Send its output when you ask for support. `make deploy` is safe to run again.

The command runs these phases:

1. Preflight checks.
2. Cluster (skipped if it exists already).
3. Add-ons and PostgreSQL.
4. Secrets.
5. Chart download and `override.yaml`.
6. DI install (`helm upgrade --install` with the post-renderer).
7. Analytic Engine (skip with `AE_ENABLED=false`).
8. Demo data and registration in DI (skip with `DEMO_DATA_ENABLED=false`).
9. API key and MCP config (`.mcp.json`).
10. Smoke tests (25 checks).
11. Time table and overview table.

You can run `make deploy` again. It skips what exists and repairs what is missing. It is safe on a running cluster.

## Log in

Open the DI URL from the overview table. Use the user `admin` and the password `pureuser`.

### Default passwords

All lab passwords are `pureuser`. Change them in `.env` before you use the cluster for anything else.

| Service | User | Password | Where to change it |
|---|---|---|---|
| DI UI and Keycloak account (realm `onprem`) | `admin` | `pureuser` | `KEYCLOAK_ADMIN_PASSWORD` in `.env` |
| Keycloak admin console (realm `master`) | `admin` | `pureuser` | `KEYCLOAK_ADMIN_PASSWORD` in `.env` |
| Demo PostgreSQL and the 4 demo SMB shares | `pureuser` | `pureuser` | `addons/demo-data/` (fixed, lab only) |

- The user name `admin` comes from `KEYCLOAK_ADMIN_USER`.
- Keycloak normally needs 10 or more characters with upper case, lower case, a digit, and a special character. `pureuser` is weaker. `scripts/keycloak-admin.sh` (step 5 of `make deploy`) removes the password policy of realm `onprem` for a weak password. A strong password keeps the policy. Keycloak 26.8 stops the realm import when the password breaks the policy (error `invalidPasswordMinLengthMessage`). So for a weak password, step 5 sets `DI_RELAX_PASSWORD_POLICY=1` and the Helm post-renderer removes the policy from the realm import ConfigMap.
- The internal passwords stay random: the PostgreSQL users `portal` and `keycloak`, the keystore password, and the master keys. They are in the cluster secrets. `make overview` shows the database passwords.
- A change in `.env` only applies to a new deploy. For a running cluster, change the Secrets `keycloak-master-admin` and `keycloak-realm-admin`, then run `scripts/keycloak-admin.sh`. For the `master` realm, also set the password in the Keycloak admin console.
The certificate comes from our own CA. The browser shows a warning. Click through it, or trust the CA:

```bash
kubectl --kubeconfig cluster/<CLUSTER_NAME>.kubeconfig get secret -n cert-manager di-root-ca \
  -o jsonpath='{.data.tls\.crt}' | base64 -d > di-root-ca.crt
```

Show the table again at any time with `make overview`.

## Commands

| Command | What it does |
|---|---|
| `make tools` | Install the needed tools on macOS with Homebrew (`Brewfile`) |
| `make preflight` | Check tools (Helm 4, Python 3.9 with venv and pip), `.env`, vCenter, and registry (read-only) |
| `make deploy` | Build everything and print the overview |
| `make overview` | Print URLs, users, and passwords |
| `make verify` | Run the smoke tests |
| `make backup` | Dump the DI databases and test the restore |
| `make api-key` | Make a DI API key and the MCP client config `build/mcp.json` (part of deploy) |
| `make demo-data` | Optional: deploy demo endpoints with fake data for DI scans (see below) |
| `make demo-data-delete` | Remove the demo endpoints |
| `make ae` | Install the Analytic Engine alone (part of deploy). `AE_FORCE=1` makes a new template |
| `make ae-delete` | Remove the Analytic Engine |
| `make ssh` | SSH to the master node |
| `make delete` | **Destroy** the cluster VMs. You must type the cluster name |
| `make rebuild` | Delete and deploy again from zero |
| `make help` | List all commands |

Single steps: `make addons`, `make secrets`, `make chart`, `make override`, `make install`.

## Demo data for DI scans (optional)

`make demo-data` deploys test endpoints with **fake** data. Use them as data sources in DI and run a scan. It is step 7 of `make deploy` (skip it with `DEMO_DATA_ENABLED=false`). `make demo-data` runs it alone. Use `ONLY=<name>` to deploy one endpoint.

The PostgreSQL and the SMB share are also registered in DI through the portal API: the credential `pureuser` and the datasource. You can scan it at once. This needs the Analytic Engine (`AE_ENABLED=true`).

| Endpoint | Connect from DI | User / password |
|---|---|---|
| PostgreSQL | host `demo-pg-rw.demo-data.svc.cluster.local`, port `5432`, database `demo` | `pureuser` / `pureuser` |
| SMB file share (Samba) | host `demo-smb.demo-data.svc.cluster.local`, port `445`, share `share` | `pureuser` / `pureuser` |
| SMB `public` (sensitivity: low) | same host, share `public` | `pureuser` / `pureuser` |
| SMB `projects` (sensitivity: high) | same host, share `projects` | `pureuser` / `pureuser` |
| SMB `backup` (sensitivity: critical) | same host, share `backup` | `pureuser` / `pureuser` |

- PostgreSQL schemas: `crm` (customers, tickets), `hr` (employees), `health` (patients, visits), `finance` (cards, IBAN), `shop` (products, orders; mostly not sensitive), `eu` (UK NI number, postcode, IBAN; GDPR), `legal` (passport, driver license, ZIP code), `ops` (API keys, tokens in plain text), `archive` (old customer records with SSN and card).
- The data has names, e-mail, phone, US SSN, date of birth, address, IP address, valid credit card numbers, valid IBANs, health data, and salary. All values are random. No real person is in it.
- SMB share folders: `HR` (employee CSV, contracts), `Finance` (cards, IBAN, payment log), `Customers` (CSV, support tickets), `Health` (patients, visit notes), `IT` (passwords, API keys), `Legal` (passport and driver license numbers), `Marketing` (leads with e-mail, phone, ZIP), `UK` (NI numbers, postcodes), `DevOps` (tokens, AWS keys, private key), `Archive` (old files, modified 2016-2019, with SSN and cards). The files are fake and the same on every run.
- SMB shares with different sensitivity: `public` (brochures, price list, no personal data; guests may read), `projects` (project plans, business contacts; login needed), `backup` (cards, SSN, IBAN, DB dump, secrets; open to guests with write access, the worst case). All are registered in DI as separate datasources, so you can compare risk and sensitivity.
- **Demo policies:** the last step of `make demo-data` runs `addons/demo-data/policies.sh`. It creates 10 policies in DI that match the data (PCI-DSS cards, SSN, HIPAA PHI, GDPR UK data, government IDs, IBAN, contact bundle, bulk personal data, stale payment data, secrets). It also activates the 3 prebuilt policies. It is idempotent (it finds policies by name; names allow only letters, digits, spaces, hyphens, underscores). Skip it with `DEMO_POLICIES_ENABLED=false`. Run it alone: `addons/demo-data/policies.sh`. The step ends with `addons/demo-data/scan.sh`: a STATISTIC scan (it refreshes the schema list), an INVENTORY_SCAN (File Intelligence, SMB shares only), and then a STANDARD scan of all demo datasources, so risk, sensitivity, and policy hits show at once. Skip it with `DEMO_SCAN_ENABLED=false`. After you change the data, run `addons/demo-data/scan.sh` again. If you add a PostgreSQL schema, run a STATISTIC scan first (it refreshes the schema list), then a STANDARD scan.
- SSL is on. If the DI connector fails, use SSL mode `require` without a CA.
- From outside the cluster: `<worker IP>:30432` (the port may be closed in your lab).
- `make overview` shows the demo rows when the endpoints exist. `make demo-data-delete` removes the endpoints, but not the credential and datasource in the portal (the API cannot delete a datasource).
- To add an endpoint: make `addons/demo-data/<name>/install.sh` (idempotent). `make demo-data` finds it by itself.
- The user name and password are weak on purpose. Use this in a lab only.

## Settings

All settings are in `.env`. See `.env-template` for the full list and the defaults.
The most used ones:

| Variable | Default | Meaning |
|---|---|---|
| `CLUSTER_NAME` | `<your user>-di` | Name of the cluster. It must be unique in the vCenter |
| `WORKER_CPU`, `WORKER_MEMORY_GB` | 8, 32 | Worker size |
| `MASTER_CPU`, `MASTER_MEMORY_GB` | 4, 8 | Master size. Not used when `SINGLE_NODE=true` (the default) |
| `SINGLE_NODE` | `true` | `true` creates one VM for master and worker. The VM gets the `WORKER_*` size. The control-plane taint is removed. `false` creates a master VM and a worker VM. Change it only before the first `make deploy` |
| `DI_BRAND` | `edi` | Chart brand. It sets the logo and licenses |
| `DI_SUBSCRIPTION_TIER` | `CONTEXT_EDITION` | Portal env var `EDI_SUBSCRIPTION_TIER`. It enables File Intelligence. `FILE_EDITION` has no content scans. Empty sets none |
| `DI_SUBSCRIPTION_PLAN` | `POC` | Portal env var `EDI_SUBSCRIPTION_PLAN`. Values: `PAID`, `POC`, `TRIAL` |
| `KEYCLOAK_ADMIN_PASSWORD` | `pureuser` | Password of both Keycloak admins (DI UI and admin console). The user is `KEYCLOAK_ADMIN_USER` (`admin`). Lab only. Step 5 runs `scripts/keycloak-admin.sh`. A password with fewer than 10 characters, or without upper case, digit, or special character, removes the password policy of realm `onprem` |
| `DI_CHART_VERSION` | `5.2.0` | DI version |
| `DI_HOST` | `di.<worker-ip>.nip.io` | Set your own DNS name if you have one |
| `API_KEY_NAME`, `API_KEY_DAYS` | `di-k8s-mcp`, 90 | Name and validity of the DI API key (30, 90, 180, or 360 days) |
| `AE_ENABLED` | `true` | Install the Analytic Engine (step 6). `false` skips it. DI datasources need it |
| `DEMO_DATA_ENABLED` | `true` | Install the demo data (step 7). `false` skips it |
| `DEMO_POLICIES_ENABLED` | `true` | Create the demo policies in DI. `false` skips them |
| `DEMO_SCAN_ENABLED` | `true` | Run the demo scans. `false` skips them. This needs `AE_ENABLED=true` |
| (all four switches) | | Accepted values: `true`, `True`, `yes`, `on`, `1` and the `false` equivalents. Spaces, `# comment`, and CRLF line ends are allowed |

## Files that the tool writes

| Path | Content | In Git? |
|---|---|---|
| `cluster/<name>.kubeconfig` | Cluster access | No |
| `build/` | Generated secrets, chart, `override.yaml`, backups, `di-api-key`, `mcp.json`, `di-root-ca.crt` | No |
| `.mcp.json` | MCP client config. It holds the API key | No |
| `.claude/settings.local.json` | Sets `NODE_EXTRA_CA_CERTS` for Claude Code | No |
| `~/.px-deploy/deployments/` | px-deploy state | No |

Your `~/.kube/config` is not changed.

## Troubleshooting

| Problem | Action |
|---|---|
| `FAIL ... is not set` | Edit `.env`. Replace the `YOUR_...` value |
| `Registry login` fails (401) | Check `REGISTRY_USER` and `REGISTRY_PASSWORD`. Ask your Everpure contact |
| `Chart ... exists` fails | Check `DI_BRAND` and `DI_CHART_VERSION` |
| vCenter does not answer | Check `VSPHERE_HOST`, the VPN, and the network |
| px-deploy version error | Keep `PXD_CREATE_ARGS=--ignore_version` in `.env` |
| VMs get no IP address | The network needs DHCP. Ask your vSphere admin |
| Browser cannot reach the URL | Check that port 443 is open from your computer to the worker VM |
| The UI shows other brand logos | Set `DI_BRAND=edi` and run `make install` |
| Name already exists in vCenter | Change `CLUSTER_NAME` |

For a pod problem, use the kubeconfig in `cluster/`:

```bash
export KUBECONFIG=$PWD/cluster/<CLUSTER_NAME>.kubeconfig
kubectl get pods -A
```

## Security notes

- `.env`, `build/`, `.mcp.json`, and `*.kubeconfig` hold secrets. They are in `.gitignore`.
- The environment is for labs and demos. It has one PostgreSQL instance and one worker.
- Flannel does not enforce NetworkPolicy.
- The vCenter password is also written to `build/px-deploy-defaults.yml` (mode 600).

## Known limits

- Airgap install and egress restriction are not tested.
- The login and the API are tested by script. The UI functions are not fully tested in a browser.
- DI detects no secrets in the demo data (API keys, private keys, `.env` files). The secrets policies have 0 hits, also with a CUSTOM scan policy that has `SECRETS_CLASSIFIER`. See `docs/components/09-demo-data.md`.
- Data Manager and Collector are not in scope. The Analytic Engine ("cluster scanner") is part of `make deploy`; skip it with `AE_ENABLED=false`. The scan test is done (2026-12-14). See `docs/components/10-analytic-engine.md`.

## Repo layout

```
README.md          this guide
.env-template      all settings (copy to .env)
Makefile           the commands
Brewfile           tools for macOS (make tools)
cluster/           px-deploy logic: create, delete, kubeconfig of the cluster
scripts/           preflight, deploy, delete, secrets, install-plugin (Helm plugin di-postrender), diagnose (failure report), verify, backup, overview, api-key
addons/            storage, cert-manager, Traefik, PostgreSQL
addons/demo-data/  optional demo endpoints with fake data (make demo-data)
addons/analytic-engine/  Analytic Engine (cluster scanner) install (make ae)
helm/              override template and the post-renderer plugin
docs/              plan, findings, one note per component, images
mock-chart/        small chart used to test the post-renderer
```

The DI chart is not changed. A Helm post-renderer converts the OpenShift parts (Routes, Service CA) to Ingress and cert-manager.
Background: `PLAN.md`, `docs/FINDINGS.md`, `docs/components/`.

## MCP server (ask DI for data)

DI has an MCP server. With it, Claude can read data from your DI, for example data sources, scans, policies, and risk.

**What `make deploy` does (phase 9, or `make api-key` alone):**
1. It logs in to the portal as the Keycloak realm admin.
2. It makes an API key (name `API_KEY_NAME`, role `DC_API`, `API_KEY_DAYS` days) with `POST /api/v1/api-keys`.
3. It writes the files `.mcp.json` and `.claude/settings.local.json` in the repo folder. It also writes `build/mcp.json`, `build/di-api-key`, and `build/di-root-ca.crt`. All files have mode 600. Git ignores them.

The command is safe to run again. It keeps the key while the key works. If the saved key is lost or invalid, it revokes the old key of the same name and makes a new one. The portal shows the token one time only.

**How to use it:**
1. Start Claude Code in the repo folder: `cd <repo> && claude`.
2. Type `/mcp`. The server `di` must show as connected.
3. Ask a question, for example: "List my DI data sources and their risk."

**Tools (read only):** `list_data_sources`, `get_data_source`, `search_datasources`, `search_documents`, `list_elements`, `get_element`, `list_scans`, `list_policies`, `list_policy_events`, `get_policy_hits_statistic`, `list_regulations`, `list_data_categories`, `get_risk_config`, `get_sensitivity_config`, `get_portal_metrics`, and more (29 in total). The endpoint is `https://<host>/api/mcp` (streamable HTTP). The key goes in the header `Authorization: Bearer <key>`.

**Use it from another folder or client:**
```
NODE_EXTRA_CA_CERTS=<repo>/build/di-root-ca.crt claude --mcp-config <repo>/build/mcp.json
```
The variable `NODE_EXTRA_CA_CERTS` is needed because the cluster has its own CA.

**Manage the key:**
- List keys: `GET /api/v1/api-keys`. Revoke a key: `POST /api/v1/api-keys/<id>/revoke` with `{"reason": "..."}`. You can also use the portal UI (Configuration, API keys).
- The key expires after `API_KEY_DAYS` days. Run `make api-key` after that. If the key is revoked or expired, `make api-key` makes a new one.
- Do not share `.mcp.json` or `build/mcp.json`. Both hold the key.
