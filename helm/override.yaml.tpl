# Values for the real onprem-openshift chart (5.2.0). Placeholders __X__ are filled by
# scripts/render-override.sh. Names match the secrets from scripts/gen-secrets.sh.
host: __HOST__
global:
  brand: __BRAND__
imagePullSecrets:
  - name: onprem-image-pull
auth:
  provider: keycloak
  keycloak:
    database:
      name: keycloak
      ssl:
        enabled: true
        mode: verify-full
        certSecret:
          name: keycloak-db-ca
          secretKey: ca.crt
      credentialsSecret:
        name: keycloak-db-credentials
components:
  portal:
    secrets:
      dbCert:
        name: portal-db-ca
        secretKey: ca.crt
    database:
      ssl:
        enabled: true
        mode: verify-full
      credentialsSecret:
        name: portal-db-credentials
    configs:
      tenants:
        name: portal-tenants-config
