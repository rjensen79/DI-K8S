# 01 Base cluster

**Goal:** a kubeadm cluster on vSphere with enough workers for DI, PostgreSQL, and add-ons.

## Sizing (proposal)
DI needs only 1.6-3.6 CPU. The extra load is PostgreSQL, ingress, cert-manager, storage, and monitoring.
- Decided: 1 worker, 8 vCPU / 32 GB. Master stays 4 vCPU / 8 GB. This is the k8s-simple default.
- 1 worker means PostgreSQL has 1 instance. No node drain or failover tests.
- k8s-simple already takes `NAME` (and `WORKER_CPU`, `WORKER_MEMORY`) on the command line. We need no copy of the template, unless we change it. Do not change k8s-simple.

## Tasks
1. (Done) All settings live in `.env`: `WORKER_CPU`, `WORKER_MEMORY_GB`, `MASTER_*`.
2. Use the default `nodes: 1` and `NODES=2` (workers + 1) in a copy of the template named for DI.
3. Use a separate `NAME` (for example `$(USER)-di`) so it does not collide with other clusters.
4. Run `make deploy verify` from k8s-simple. Confirm with the user first (shared vCenter).
5. Check the DHCP scope has room for 2 new leases (plus kube-vip service IPs).
6. Add disk: workers need extra disks for PostgreSQL and storage. px-deploy has a root disk only. Check whether the terraform patch must add a data disk [VERIFY].

## Prerequisites on the Mac (checked 2026-12-14)
- Present: docker (image `px-deploy`), `~/.px-deploy`, kubectl, kubectx.
- Missing: `helm` (Helm v4.x). Needed from component 02.

## Result (2026-12-14)
- Deployed: `make deploy verify NAME=rjensen-di CREATE_ARGS=--ignore_version` in k8s-simple. The px-deploy image is 6.8 and the latest is 6.8.3, so the version check needs the flag.
- Nodes: master-1 (10.225.115.152) and node-1-1 (10.225.115.150). Kubernetes v1.35.6, Rocky Linux 9.5, containerd 2.2.10. Both Ready. All kube-system pods Ready.
- Kubeconfig: `~/Git/k8s-simple/rjensen-di.kubeconfig`. kubectl context: `pxd-rjensen-di`.
- Not done: extra data disk (not needed for local-path).

## Done when
`kubectl get nodes` shows 2 Ready nodes and `kube-system` pods are Ready.

## Risks
- One VM size per role in px-deploy. The extra disk may need a new terraform patch.
- Flannel has no NetworkPolicy enforcement. The DI chart policies are accepted but not enforced. Acceptable for a lab.
