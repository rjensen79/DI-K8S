# 01 Base cluster

**Goal:** a kubeadm cluster on vSphere with enough workers for DI, PostgreSQL, and add-ons.

## Sizing (proposal)
DI needs only 1.6-3.6 CPU. The extra load is PostgreSQL, ingress, cert-manager, storage, and monitoring.
- 3 workers, 8 vCPU / 32 GB each. Master stays 4 vCPU / 8 GB.
- 3 workers allow a 3-instance PostgreSQL (one per node) and a node drain.
- Fewer is possible: 2 workers for a minimal test. Decide after component 03.

## Tasks
1. Create `inventory.example.yaml` with `workers`, `worker_cpu`, `worker_memory`.
2. Change `templates/staines-k8s.yml` to `nodes: 3` and set `NODES=4` in the Makefile (workers + 1). Do this in k8s-simple, or in a copy named for DI.
3. Use a separate `NAME` (for example `$(USER)-di`) so it does not collide with other clusters.
4. Run `make deploy verify` from k8s-simple. Confirm with the user first (shared vCenter).
5. Check the DHCP scope has room for 4 new leases.
6. Add disk: workers need extra disks for PostgreSQL and storage. px-deploy has a root disk only. Check whether the terraform patch must add a data disk [VERIFY].

## Done when
`kubectl get nodes` shows 4 Ready nodes and `kube-system` pods are Ready.

## Risks
- One VM size per role in px-deploy. The extra disk may need a new terraform patch.
- Flannel has no NetworkPolicy enforcement. The DI chart policies are accepted but not enforced. Acceptable for a lab.
