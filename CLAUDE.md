# CLAUDE.md

This file gives guidance to Claude Code (claude.ai/code) when it works with code in this repository.

## Purpose

This repository will automate the install of a vanilla Kubernetes cluster and Data Intelligence (DI) 5.2.0 on it.
The DI install guide is written for OpenShift. We adapt it to vanilla Kubernetes (kubeadm).
The base cluster is built with px-deploy on vSphere. The logic is in `cluster/` (adapted from k8s-simple).

## Status

Components 01 to 07 are done. Component 09 (demo data for DI scans, `make demo-data`) has a PostgreSQL endpoint. It is step 7 of `make deploy` and is registered in DI through the portal API (credential `pureuser` and datasource). Component 10 (Analytic Engine "cluster scanner") is step 6 of `make deploy`. Component 08 is partly done (backup, restore, rotation tested; airgap and egress restriction are open).
The repo is self-contained. An external user fills `.env`, then runs `make preflight` and `make deploy`. See `README.md`.

- `PLAN.md`: component table, repo layout, and open questions.
- `docs/FINDINGS.md`: findings from the DI guide and the base cluster.
- `docs/components/01-*.md` to `08-*.md`: one file per component.
- All settings are in `.env` (template: `.env-template`). Defaults are in `scripts/load-env.sh`.
- `cluster/` holds our own px-deploy logic. `scripts/gen-px-defaults.sh` builds the px-deploy settings from `.env`.

Read `PLAN.md` first. Update the status column in `PLAN.md` when a component starts or ends.

## Plan summary

| # | Component | Depends on |
|---|---|---|
| 01 | Base cluster: 1 worker (8 vCPU, 32 GB), master 4 vCPU / 8 GB, from a copy of k8s-simple | - |
| 02 | Add-ons: local-path storage class, kube-vip (DHCP), ingress, cert-manager | 01 |
| 03 | PostgreSQL 17.7+ (CloudNativePG proposed), SSL, SSD storage | 02 |
| 04 | Secrets and config: one idempotent script | 02, 03 |
| 05 | Chart adaptation: remove OpenShift Routes and Service CA, use Ingress and cert-manager (post-renderer, no fork) | registry access |
| 06 | DI install: `helm upgrade --install` with a generated `override.yaml` | 01-05 |
| 07 | Verify and smoke tests | 06 |
| 08 | Day 2 and airgap | 06 |

Component 05 is the main risk. Start it early.

## Key facts

- Chart: `oci://repo-docker.1touch.io/v5/<brand>/helm/onprem-openshift` (Helm v4.x). It needs registry credentials. The `<brand>` name is not confirmed.
- The chart creates no application secrets. We create all of them before install.
- PostgreSQL is not in the chart. It must be 17.7 or newer, on SSD block storage.
- Minimum resources: 1.6 CPU / 1.7 Gi (Keycloak, no AI); 3.6 CPU / 5.7 Gi (Keycloak, AI).
- The base cluster has only kubeadm and Flannel. It has no storage, ingress, load balancer, or NetworkPolicy enforcement.
- From the Mac, ports 80, 22, and 6443 reach the lab. Port 443 is expected to be open (not tested). The user will get it opened if needed. Fallback: `kubectl port-forward` or a lab host.
- Parts of the guide were only summarized. Items marked `[VERIFY]` in the docs need a check against the live guide.
- Data Manager, Collector, and Analytic Engine are not in the guide that we read.

## Open questions

1. Registry credentials, brand, and chart version.
2. Does the vendor have a plain-Kubernetes chart?
3. Decided: Keycloak, AI off.
4. Decided: local-path storage.
5. Decided: nip.io name. Load balancer: kube-vip with DHCP (to test).
6. Test that port 443 is open from the Mac (expected: yes).

## Guidelines

- The target is a shared vSphere environment. Confirm with the user before you run `make deploy`, `make delete`, or any command that changes vCenter or a live cluster.
- Do not change `~/Git/k8s-simple` without the user's approval. This repo no longer needs it.
- Do not commit secrets, kubeconfig files, registry credentials, or generated keys. Add them to `.gitignore`.
- Patch the chart with `helm template` and a post-renderer. Do not fork the chart.
- Keep `PLAN.md`, `docs/FINDINGS.md`, and the component files up to date when decisions change.
- Keep `README.md` up to date when code exists.
- Answer the user in Simplified Technical English (see the global instructions).
