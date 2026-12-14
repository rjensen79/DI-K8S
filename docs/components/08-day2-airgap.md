# 08 Day 2 and airgap

- Upgrade: rerun `helm upgrade --install` with a new version. Test on a copy first.
- Backup and restore of PostgreSQL (CloudNativePG backup or `pg_dump`).
- Secret rotation: Keycloak admin secrets are not managed by the chart. Update the Secret, then restart the pod.
- Airgap: Zarf pull and mirror, a local registry, `global.registry`. Needs `zarf` CLI and the signing key.
- Restrict egress: `networkPolicy.egress.allowAll: false` plus custom rules. Needs a CNI that enforces NetworkPolicy.
- Next guides to read: Analytic Engine Deployment, Custom Docker Registry, Encryption.

## Result so far (2026-12-14)

### Backup and restore of PostgreSQL: done
- `make backup` (`scripts/backup-db.sh --test-restore`): `pg_dump -Fc` of `portal` and `keycloak` into `build/backups/<time>/` (ignored by Git; the dumps hold real data). The restore test loads each dump into a temporary database, compares the row count of every table, and drops the database.
- Result: portal 102 tables / 7628 rows match; keycloak 101 tables / 1670 rows match. Dump size about 250 KB each.
- Lesson: the first version of the row-count check was wrong (a `kubectl exec -i` inside a `while read` loop ate the table list, so it compared 1 table). Always check that the number of compared tables is plausible.
- Not done: scheduled backups, an off-cluster copy, CloudNativePG `Backup` objects (they need an object store, and the lab has none). The restore into the live database (disaster recovery) is not tested.

### Upgrade: tested with the same chart version
- **Chart bug found.** Chart 5.2.0 puts `hash/<secret>` annotations on the pods. The helper `lookup.for.checksum` calls `lookup` with kind `Secrets` or `ConfigMaps` (plural). Helm 4 does not find objects with these kinds (`Secret` works, `Secrets` does not), so the chart writes a random hash. Result: every `helm upgrade` restarts all pods, even with no change.
- **Fix without a fork:** the post-renderer replaces each `hash/<name>` with a SHA-256 of the real `data` (from the rendered stream, or from the cluster with `kubectl`). Tested: the second upgrade after the fix left all pods untouched (same pod names, no restarts).
- **Rotation trigger works:** a new key in `portal-db-ca` followed by `helm upgrade` replaced only the portal pod. The frontend and Keycloak pods stayed. After removing the key and upgrading again, the portal pod was replaced again.
- Consequence for operators: after you change a Secret that the chart tracks, run `make install` (or `helm upgrade`). The pods that use it restart by themselves. Without the upgrade, pods keep the old value.
- Not tested: an upgrade to a newer chart version (only `5.2.0` exists as a final tag for brand `ibm`; there are `5.2.1-rc.*` tags). Test it on a copy of the cluster first (`make rebuild`).
- Not tested: `helm template --dry-run=server` together with the plugin hung once. Use `helm upgrade --install` or `make chart-check`.

### Secret rotation
- Chart-tracked secrets (see above): change the Secret, then `make install`.
- `scripts/gen-secrets.sh` never changes an existing object. To rotate a generated value, delete the Secret, run the script, then `make install`.
- Keycloak admin passwords: the chart does not manage them. The bootstrap admin (`keycloak-master-admin`) is read only on the first start, and the realm is imported only once. Changing the Secret does not change the password inside Keycloak. Change it in Keycloak (admin console or API) and update the Secret to match [VERIFY]. Not tested.
- Database passwords: the `keycloak` role password comes from `di-pg-keycloak` (CloudNativePG managed role). The `portal` password is in `di-pg-app`. Rotation needs both the secret copies in `portal-db-credentials`, `keycloak-db-credentials`, and `portal-tenants-config`. Not tested.
- Tenant ID: do not change it after the first start. If it must change, delete the Keycloak realm and restart Keycloak (see component 07).

### Airgap: looked at, not tested
- Package: `oci://repo-docker.1touch.io/v5/ibm/zarf/onprem-openshift:5.2.0`, one platform (amd64), 306 layers, **6.79 GiB**. The `zarf` CLI is not installed on the Mac.
- The chart values already have `global.registry`, which retargets all images to one registry.
- Open: install `zarf`; a mirror registry in the lab; the signing key [VERIFY]; the other images that this install uses outside the package (PostgreSQL image from ghcr.io, Traefik, cert-manager, local-path, metrics-server, busybox/alpine test images, the kubeadm images).

### Egress restriction: not testable here
- `networkPolicy.egress.allowAll: false` needs a CNI that enforces NetworkPolicy. Flannel does not, so the chart policies are accepted but not enforced. No test possible without a new CNI (for example Calico).

### Still open from the first list
- Next guides to read: Analytic Engine Deployment, Custom Docker Registry, Encryption.
