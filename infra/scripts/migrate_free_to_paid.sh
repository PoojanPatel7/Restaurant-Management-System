#!/usr/bin/env bash
set -euo pipefail

# Zero-trouble cutover script: Supabase Free (Mumbai) -> Paid Postgres
# (AWS Lightsail Mumbai or Supabase Pro).
#
# Usage:
#   export SOURCE_DATABASE_URL="postgresql://postgres.<ref>:<pass>@db.<ref>.supabase.co:5432/postgres?sslmode=require"
#   export TARGET_DATABASE_URL="postgresql://postgres:<pass>@127.0.0.1:5432/plategrid"
#   ./infra/scripts/migrate_free_to_paid.sh

: "${SOURCE_DATABASE_URL:?Set SOURCE_DATABASE_URL (direct session port 5432 Postgres URI)}"
: "${TARGET_DATABASE_URL:?Set TARGET_DATABASE_URL (target direct Postgres URI)}"

WORKDIR="$(mktemp -d)"
DUMP_FILE="${WORKDIR}/plategrid_cutover.dump"
trap 'rm -rf "${WORKDIR}"' EXIT

CORE_TABLES=(
  "restaurants"
  "restaurant_counters"
  "users"
  "paired_devices"
  "menu_categories"
  "menu_items"
  "restaurant_tables"
  "table_sessions"
  "kot_orders"
  "bills"
  "audit_logs"
  "tenant_subscriptions"
)

echo "[1/4] Dumping public schema from Supabase Free..."
pg_dump \
  --format=custom \
  --no-owner \
  --no-privileges \
  --schema=public \
  --file="${DUMP_FILE}" \
  "${SOURCE_DATABASE_URL}"

echo "[2/4] Restoring into Paid Postgres target..."
pg_restore \
  --clean \
  --if-exists \
  --no-owner \
  --no-privileges \
  --single-transaction \
  --dbname="${TARGET_DATABASE_URL}" \
  "${DUMP_FILE}"

echo "[3/4] Verifying row-count parity across core tables..."
mismatch=0
for tbl in "${CORE_TABLES[@]}"; do
  src_count="$(psql "${SOURCE_DATABASE_URL}" -Atqc "SELECT COUNT(*) FROM public.${tbl};")"
  dst_count="$(psql "${TARGET_DATABASE_URL}" -Atqc "SELECT COUNT(*) FROM public.${tbl};")"
  printf "  %-24s source=%-8s target=%-8s\n" "${tbl}" "${src_count}" "${dst_count}"
  if [ "${src_count}" != "${dst_count}" ]; then
    echo "ERROR: Row count mismatch on table ${tbl}!" >&2
    mismatch=1
  fi
done

if [ "${mismatch}" -ne 0 ]; then
  exit 1
fi

echo "[4/4] Verifying audit_logs cryptographic hash-chain integrity..."
broken_links="$(psql "${TARGET_DATABASE_URL}" -Atqc "
  WITH ordered AS (
    SELECT
      restaurant_id,
      entry_hash,
      prev_hash,
      LAG(entry_hash) OVER (PARTITION BY restaurant_id ORDER BY seq ASC, id ASC) AS expected_prev
    FROM public.audit_logs
  )
  SELECT COUNT(*)
  FROM ordered
  WHERE expected_prev IS NOT NULL
    AND COALESCE(prev_hash, '') <> COALESCE(expected_prev, '');
")"

echo "  Broken audit hash-chain links: ${broken_links}"
if [ "${broken_links}" != "0" ]; then
  echo "ERROR: audit_logs hash-chain integrity check failed!" >&2
  exit 1
fi

echo "SUCCESS: Migration verified cleanly with full row-count parity and intact audit chain."
