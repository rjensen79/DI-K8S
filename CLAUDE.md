# CLAUDE.md

This file gives guidance to Claude Code (claude.ai/code) when it works with code in this repository.

## Purpose

This repository will automate the install of a vanilla Kubernetes cluster and Data Intelligence (DI) 5.2.0 on it.
The DI install guide is written for OpenShift. We adapt it to vanilla Kubernetes (kubeadm).
The base cluster is built with px-deploy on vSphere. The logic is in `cluster/` (adapted from k8s-simple).

## Status

Components 01 to 07 and 10 are done. Component 09 is done for its two endpoints. Component 08 is partly done.

- Live cluster (2026-12-14): `master-1` (10.225.115.163) and `node-1-1` (10.225.115.164), Kubernetes v1.35.6.
- DI 5.2.0, brand `edi`, runs in namespace `di` (pods `frontend`, `keycloak`, `portal`). Host: `di.10-225-115-164.nip.io`.
- Component 10 (Analytic Engine "cluster scanner") runs in namespace `di-ae`. It is step 6 of `make deploy`. The scan test is done (2026-12-14): all 5 demo datasources scanned with status COMPLETED.
- Component 09 (demo data, namespace `demo-data`) has a PostgreSQL endpoint and an SMB share. It is step 7 of `make deploy`. A portal API call registers both in DI (credential `pureuser` and datasource).
- Component 08: backup, restore, and rotation are tested. Airgap and egress restriction are open.
- API key and MCP config are step 8 of `make deploy` (`make api-key`, `scripts/api-key.sh`). The script makes the key `di-k8s-mcp` (role `DC_API`, 90 days) and writes `build/mcp.json`. Tested with a `list_data_sources` call.

The repo is self-contained. An external user fills `.env`, then runs `make preflight` and `make deploy`. See `README.md`.

Kubeconfig: the repo kubeconfig is `cluster/rjensen-di.kubeconfig` (in `.gitignore`). The scripts load it through `scripts/load-env.sh`. For manual `kubectl`, run `export KUBECONFIG=$PWD/cluster/rjensen-di.kubeconfig` in the repo root. The default `~/.kube/config` is for an old cluster. Do not use or change it.

- `PLAN.md`: component table, repo layout, and open questions.
- `docs/FINDINGS.md`: findings from the DI guide and the base cluster.
- `docs/components/01-*.md` to `10-*.md`: one file per component.
- All settings are in `.env` (template: `.env-template`). Defaults are in `scripts/load-env.sh`.
- `cluster/` holds our own px-deploy logic. `scripts/gen-px-defaults.sh` builds the px-deploy settings from `.env`.

Read `PLAN.md` first. Update the status column in `PLAN.md` when a component starts or ends.

## Plan summary

| # | Component | Depends on |
|---|---|---|
| 01 | Base cluster: 1 worker (8 vCPU, 32 GB), master 4 vCPU / 8 GB, from a copy of k8s-simple | - |
| 02 | Add-ons: local-path storage class, Traefik ingress (hostNetwork on the worker; kube-vip with DHCP failed), cert-manager | 01 |
| 03 | PostgreSQL 17.7+ (CloudNativePG proposed), SSL, SSD storage | 02 |
| 04 | Secrets and config: one idempotent script | 02, 03 |
| 05 | Chart adaptation: remove OpenShift Routes and Service CA, use Ingress and cert-manager (post-renderer, no fork) | registry access |
| 06 | DI install: `helm upgrade --install` with a generated `override.yaml` | 01-05 |
| 07 | Verify and smoke tests | 06 |
| 08 | Day 2 and airgap | 06 |
| 09 | Demo data for DI scans (PostgreSQL, SMB), registered in DI | 03, 06 |
| 10 | Analytic Engine "cluster scanner" | 06 |

## Key facts

- Chart: `oci://repo-docker.1touch.io/v5/<brand>/helm/onprem-openshift` (Helm v4.x). It needs registry credentials. Brand: `edi` (set in `.env` as `DI_BRAND`). Version: 5.2.0.
- The chart creates no application secrets. We create all of them before install.
- PostgreSQL is not in the chart. It must be 17.7 or newer, on SSD block storage.
- Minimum resources: 1.6 CPU / 1.7 Gi (Keycloak, no AI); 3.6 CPU / 5.7 Gi (Keycloak, AI).
- The base cluster has only kubeadm and Flannel. Component 02 adds storage, ingress, and cert-manager. There is no load balancer and no NetworkPolicy enforcement.
- From the Mac, ports 80, 22, 6443, and 443 reach the lab. Port 443 was tested on 2026-12-14.
- The portal has an API key endpoint (used by `scripts/api-key.py`):
  - `GET /api/v1/api-keys` lists the keys. `GET /api/v1/api-keys/roles` lists the roles.
  - `POST /api/v1/api-keys` creates a key. Body: `{name, durationDays (30/90/180/360), roles:["DC_API"]}`.
  - `POST /api/v1/api-keys/{id}/revoke` revokes a key. Body: `{reason}`.
  - The create response shows the token one time only. Do not store the token in Git.
  - Log in as the Keycloak realm admin first (see `addons/analytic-engine/di_login.py`).
  - One key, `di-k8s-key`, was created by hand.
- The portal has an MCP server at `/api/mcp` (streamable HTTP, server `v5-dc-portal-mcp`, 29 read-only tools). It accepts the API key as `Authorization: Bearer <key>`. The script writes `.mcp.json` and `.claude/settings.local.json` (both ignored by git). Claude Code started in the repo folder finds the server `di` by itself.
- Parts of the guide were only summarized. Items marked `[VERIFY]` in the docs need a check against the live guide.
- Data Manager, Collector, and Analytic Engine are not in the guide that we read.

## Open questions

1. Decided: registry credentials are in `.env`, brand `edi`, chart version 5.2.0.
2. Does the vendor have a plain-Kubernetes chart?
3. Decided: Keycloak, AI off.
4. Decided: local-path storage.
5. Decided: nip.io name. kube-vip with DHCP failed. Traefik uses hostNetwork on the worker.
6. Closed: port 443 is open from the Mac (tested 2026-12-14).
7. Decided: yes, `/api/mcp` is a DI MCP server and it accepts the API key.

## Guidelines

- The target is a shared vSphere environment. Confirm with the user before you run `make deploy`, `make delete`, or any command that changes vCenter or a live cluster.
- Do not change `~/Git/k8s-simple` without the user's approval. This repo no longer needs it.
- Do not commit secrets, kubeconfig files, registry credentials, or generated keys. Add them to `.gitignore`.
- Patch the chart with `helm template` and a post-renderer. Do not fork the chart.
- Keep `PLAN.md`, `docs/FINDINGS.md`, and the component files up to date when decisions change.
- Keep `README.md` up to date when code exists. When you add, change, or remove a feature, command, setting, file, or `make deploy` step, update `README.md` in the same change. `README.md` must describe all features of this repo (commands, phases, settings, files, MCP, demo data, Analytic Engine). Check it before every commit.
- Answer the user in Simplified Technical English (see the global instructions).
