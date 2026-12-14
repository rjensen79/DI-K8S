#!/usr/bin/env bash
# Dumps the DI databases (portal, keycloak) to build/backups/<timestamp>/ with pg_dump (custom format).
# Dumps hold real data: build/ is ignored by Git. Keep the files safe.
# Usage: scripts/backup-db.sh [--test-restore]
#   --test-restore restores each dump into a temporary database, compares row counts, then drops it.
set -euo pipefail
cd "$(dirname "$0")/.."
. scripts/load-env.sh
NS="${DI_NAMESPACE:-di}"; POD=$(kubectl -n "$NS" get cluster di-pg -o jsonpath='{.status.currentPrimary}')
pg() { kubectl -n "$NS" exec -i "$POD" -c postgres -- "$@"; }
DIR="build/backups/$(date +%Y%m%d-%H%M%S)"; mkdir -p "$DIR"

counts() { # counts <db>: "table rows" for every table outside the system schemas, sorted (one query)
  pg psql -d "$1" -At -F ' ' -c "select schemaname||'.'||tablename, (xpath('/row/c/text()', query_to_xml(format('select count(*) as c from %I.%I', schemaname, tablename), false, true, '')))[1]::text from pg_tables where schemaname not in ('pg_catalog','information_schema') order by 1"
}

for DB in portal keycloak; do
  pg pg_dump -Fc -d "$DB" > "$DIR/$DB.dump"
  echo "Dumped $DB: $(wc -c < "$DIR/$DB.dump" | tr -d ' ') bytes -> $DIR/$DB.dump"
  if [ "${1:-}" = "--test-restore" ]; then
    T="restore_test_$DB"
    pg psql -Atc "drop database if exists $T" >/dev/null
    pg psql -Atc "create database $T" >/dev/null
    pg pg_restore --no-owner --no-privileges -d "$T" < "$DIR/$DB.dump" 2>"$DIR/$DB.restore.err" || true
    counts "$DB" > "$DIR/$DB.counts.src"; counts "$T" > "$DIR/$DB.counts.restored"
    if diff -q "$DIR/$DB.counts.src" "$DIR/$DB.counts.restored" >/dev/null; then
      echo "  RESTORE OK: $(wc -l < "$DIR/$DB.counts.src" | tr -d ' ') tables, $(awk '{s+=$2} END{print s+0}' "$DIR/$DB.counts.src") rows match"
    else
      echo "  RESTORE DIFFERS:"; diff "$DIR/$DB.counts.src" "$DIR/$DB.counts.restored" | head; RC=1
    fi
    pg psql -Atc "drop database $T" >/dev/null
  fi
done
exit "${RC:-0}"
