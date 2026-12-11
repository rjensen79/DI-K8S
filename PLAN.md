# Plan: automated vanilla K8s + Data Intelligence (DI) 5.2.0 install

Decisions:
- Platform: vanilla Kubernetes (kubeadm), not OpenShift.
- Base cluster: reuse `~/Git/k8s-simple` (px-deploy on vSphere, Staines). Add more workers.
- Findings and gaps: see `docs/FINDINGS.md`.

We build one component at a time. Each component has its own file in `docs/components/`, with a goal, tasks, inputs, outputs, and a "done" check.

| # | Component | Depends on | Status |
|---|---|---|---|
| 01 | [Base cluster](docs/components/01-base-cluster.md) | - | open |
| 02 | [Cluster add-ons](docs/components/02-cluster-addons.md) (storage, LB, ingress, cert-manager) | 01 | open |
| 03 | [PostgreSQL](docs/components/03-postgresql.md) | 02 | open |
| 04 | [Secrets and config](docs/components/04-secrets.md) | 02, 03 | open |
| 05 | [Chart adaptation for vanilla K8s](docs/components/05-chart-adaptation.md) | - (needs registry access) | open |
| 06 | [DI install](docs/components/06-di-install.md) | 01-05 | open |
| 07 | [Verify and smoke tests](docs/components/07-verify.md) | 06 | open |
| 08 | [Day 2 and airgap](docs/components/08-day2-airgap.md) | 06 | later |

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
4. Storage: Portworx (Pure), vSphere CSI, or local-path for the lab? (02)
5. DNS name and IP range for the load balancer. (02)
6. HTTPS (443) does not pass from the Mac to the lab. How do we test the UI? Port-forward, or a jump host in the lab. (07)
