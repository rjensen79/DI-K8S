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
  - Registry credentials: not yet available. Component 05 waits for them.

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

Component 05 is the biggest risk. Start it early, in parallel with 01.

## Proposed repo layout
```
DI-K8S/
  PLAN.md, docs/            plan, findings, component notes
  inventory.example.yaml    one input file (host, brand, version, IdP, AI, sizes)
  Makefile                  make cluster | addons | db | secrets | chart | install | verify
  scripts/                  preflight.sh, gen-secrets.sh, verify.sh
  addons/                   Helm values and manifests for component 02
  helm/                     override.yaml template, post-render patches (component 05)
```
`~/Git/k8s-simple` stays a separate repo. DI-K8S calls it (path set in the inventory) or copies its template.

## Open questions (needed before the matching component)
1. Registry credentials for `repo-docker.1touch.io`, and the correct `<brand>` and version. (05)
2. Does the vendor have a plain-K8s chart? If yes, 05 is small. (05)
3. Keycloak or Okta? AI on or off? (04, 06)
4. Storage: decided, local-path. Check the SSD requirement for PostgreSQL. (02, 03)
5. DNS name and IP range for the load balancer. (02)
6. Port 443 from the Mac to the lab: tested 2026-12-14, it is open (HTTPS to the worker IP returns 200). Closed.
