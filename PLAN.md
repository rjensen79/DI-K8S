# Plan: automated vanilla K8s + Data Intelligence (DI) 5.2.0 install

Decisions:
- Platform: vanilla Kubernetes (kubeadm), not OpenShift.
- Base cluster: reuse `~/Git/k8s-simple` (px-deploy on vSphere, Staines). Add more workers.
- Findings and gaps: see `docs/FINDINGS.md`.
- Interview decisions (2026-12-14):
  - IdP: Keycloak. AI: off. DI version: 5.2.0.
  - Storage: local-path (lab only). PostgreSQL: CloudNativePG, 1 instance.
  - Cluster: copy of the k8s-simple template with a new `NAME`. 1 worker (8 vCPU / 32 GB). k8s-simple stays unchanged.
  - DNS: nip.io name. TLS: self-signed CA with cert-manager.
  - Load balancer: kube-vip with DHCP FAILED (no DHCP offer). Use Traefik with hostNetwork on the worker. Name: `<name>.10-225-115-150.nip.io`.
  - Network: nodes have direct internet access. Port 443 from the Mac is expected open.
  - Goal: lab demo, rebuild on demand. No HA.
  - No live access to the DI guide. Items marked `[VERIFY]` stay open.
  - Registry credentials: available (in `.env`).
  - Brand: `edi` (changed from `ibm` on 2026-12-14). `ibm` shows IBM logos and an IBM license "5.0" in the UI. `edi` shows neither.

We build one component at a time. Each component has its own file in `docs/components/`, with a goal, tasks, inputs, outputs, and a "done" check.

| # | Component | Depends on | Status |
|---|---|---|---|
| 01 | [Base cluster](docs/components/01-base-cluster.md) | - | done (2026-12-14) |
| 02 | [Cluster add-ons](docs/components/02-cluster-addons.md) (storage, LB, ingress, cert-manager) | 01 | done (2026-12-14) |
| 03 | [PostgreSQL](docs/components/03-postgresql.md) | 02 | done (2026-12-14) |
| 04 | [Secrets and config](docs/components/04-secrets.md) | 02, 03 | done, with [VERIFY] items (2026-12-14) |
| 05 | [Chart adaptation for vanilla K8s](docs/components/05-chart-adaptation.md) | - (needs registry access) | done (2026-12-14): real chart 5.2.0 (brand ibm) renders and passes server dry-run |
| 06 | [DI install](docs/components/06-di-install.md) | 01-05 | done (2026-12-14): 3 pods Ready |
| 07 | [Verify and smoke tests](docs/components/07-verify.md) | 06 | done (2026-12-14): clean rebuild in 12 min, 25/25 checks pass |
| 08 | [Day 2 and airgap](docs/components/08-day2-airgap.md) | 06 | started (2026-12-14): backup, upgrade, rotation tested; airgap and egress open |
| 09 | [Demo data for DI scans](docs/components/09-demo-data.md) (optional) | 03 | postgres endpoint done (2026-12-14); smb endpoint done (Samba share, registered in DI): step 7 of `make deploy`; registered in DI by API (credential `pureuser` + datasource); open: DI detects no secrets (2026-12-14) |
| 10 | [Analytic Engine](docs/components/10-analytic-engine.md) | 06 | done (2026-12-14): step 6 of `make deploy`; "cluster scanner" ONLINE; scan test done (2026-12-14): 10 scans of the 5 demo datasources COMPLETED |

Component 05 is the biggest risk. Start it early, in parallel with 01.

## Requirements from the user (done 2026-12-14)
1. **One Makefile to deploy and delete the whole environment.** `make deploy` builds everything. `make delete` removes everything. Built: `make deploy` (`scripts/deploy.sh`), `make delete` (`scripts/delete.sh`), `make overview` (`scripts/overview.sh`), and `make rebuild` (delete without a question, then deploy).
2. **Overview at the end of `make deploy`.** It lists every service the user can open, with the URL, user name, and password. Example of the layout (values come from the cluster, not from files in Git):

   | Service | URL | Username | Password |
   |---|---|---|---|
   | DI (realm `onprem`) | https://\<host\>/ | admin | \<from secret `keycloak-realm-admin`\> |
   | Keycloak master admin | https://\<host\>/keycloak/admin/master/console/ | admin | \<from secret `keycloak-master-admin`\> |

   Add more rows when more services are exposed (for example PostgreSQL or a registry, if the user can reach them). Read the passwords from the cluster secrets at the end of the run. Do not store them in Git. Print the table to the terminal only.
3. `make delete` asks you to type the cluster name, because it destroys VMs in the shared vCenter. `YES=1 make delete` skips the question.

Tested: `make overview` prints the table. `make delete` cancels on a wrong answer and on no input (the real delete ran earlier in the clean rebuild test). `make deploy` on the existing cluster skips creation, changes no pod (287 s), passes 25 of 25 checks, and prints the table. `make deploy` on a missing cluster is the rebuild path (718 s).

## Repo layout
```
DI-K8S/
  README.md                 guide for external users
  .env-template             the one input file (copy to .env)
  Makefile                  make preflight | deploy | delete | overview | verify | ...
  cluster/                  own copy of the px-deploy cluster logic (no k8s-simple needed)
  scripts/                  preflight, deploy, delete, secrets, verify, backup, ...
  addons/                   Helm values and manifests for component 02/03
  helm/                     override template, post-renderer plugin (component 05)
  docs/                     findings, component notes, images
```
The repo is self-contained. It does not need `~/Git/k8s-simple`.

## Open questions (needed before the matching component)
1. Registry credentials for `repo-docker.1touch.io`, and the correct `<brand>` and version. (05)
2. Does the vendor have a plain-K8s chart? If yes, 05 is small. (05)
3. Keycloak or Okta? AI on or off? (04, 06)
4. Storage: decided, local-path. Check the SSD requirement for PostgreSQL. (02, 03)
5. DNS name and IP range for the load balancer. (02)
6. Port 443 from the Mac to the lab: tested 2026-12-14, it is open (HTTPS to the worker IP returns 200). Closed.
