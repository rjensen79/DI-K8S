#!/usr/bin/env bash
# Sets the Keycloak admin password (realm onprem) to the password in the Secret keycloak-realm-admin.
# The realm password policy needs 10+ chars with upper, lower, digit, and special char.
# When the password is weaker (the lab default is pureuser), this script removes the policy of realm onprem.
# Idempotent. Needs the Keycloak pod. The master realm has no policy.
# Usage: scripts/keycloak-admin.sh
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
NS="$DI_NAMESPACE"
sec() { kubectl -n "$NS" get secret "$1" -o jsonpath="{.data.$2}" | base64 -d; }
MP=$(sec keycloak-master-admin password); MU=$(sec keycloak-master-admin username)
RP=$(sec keycloak-realm-admin password);  RU=$(sec keycloak-realm-admin username)
WEAK=false
[[ ${#RP} -ge 10 && $RP =~ [A-Z] && $RP =~ [a-z] && $RP =~ [0-9] && $RP =~ [^A-Za-z0-9] ]] || WEAK=true
kubectl -n "$NS" exec -i deploy/keycloak -- env MU="$MU" MP="$MP" RU="$RU" RP="$RP" WEAK="$WEAK" sh -c '
K=/opt/keycloak/bin/kcadm.sh; export HOME=/tmp
$K config credentials --server http://localhost:8080/keycloak --realm master --user "$MU" --password "$MP" >/dev/null
if [ "$WEAK" = true ]; then
  echo "Weak password: removing the password policy of realm onprem (lab setting)."
  echo "{\"passwordPolicy\":\" \"}" | $K update realms/onprem -f -
fi
$K set-password -r onprem --username "$RU" --new-password "$RP"
echo "Keycloak admin password of realm onprem is set."'
