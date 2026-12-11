# 08 Day 2 and airgap (later)

- Upgrade: rerun `helm upgrade --install` with a new version. Test on a copy first.
- Backup and restore of PostgreSQL (CloudNativePG backup or `pg_dump`).
- Secret rotation: Keycloak admin secrets are not managed by the chart. Update the Secret, then restart the pod.
- Airgap: Zarf pull and mirror, a local registry, `global.registry`. Needs `zarf` CLI and the signing key.
- Restrict egress: `networkPolicy.egress.allowAll: false` plus custom rules. Needs a CNI that enforces NetworkPolicy.
- Next guides to read: Analytic Engine Deployment, Custom Docker Registry, Encryption.
