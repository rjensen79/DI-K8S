# 03 PostgreSQL

**Goal:** PostgreSQL 17.7+ on SSD storage, with SSL, for portal and Keycloak.

## Options
- A. CloudNativePG operator in the cluster. Recommended: automatic CA, SSL, backups, failover.
- B. A separate VM with Ansible. Simpler to reason about, but outside K8s.

## Tasks
1. Install the operator (A). Create a Cluster with image 17.x (check minor >= 17.7).
2. Set the PVC to the SSD storage class. Run the three fio tests from the guide (WAL, random, sequential) and save results.
3. Create DBs and users with the guide SQL: portal DB, and Keycloak DB if Keycloak is used.
4. Export the CA as Secrets `<pg-ca-secret>` (key `ca.crt`) in the DI namespace.
5. Export credentials as Secrets with keys host, port, dbname, user, password.
6. Allow traffic from the DI namespace to port 5432.

## Done when
`psql` from a pod in the DI namespace connects with SSL and verifies the CA.
