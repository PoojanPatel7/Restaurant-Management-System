#!/usr/bin/env bash
# Nightly Encrypted PostgreSQL Backup (04:00 IST cron / systemd timer)
# Produces AES-256-GCM custom pg_dump + SHA-256 manifest, prunes >30 days local,
# and optionally replicates to Cloudflare R2 / S3 when R2_BUCKET_URI is configured.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUTPUT_DIR="${BACKUP_DUMP_DIR:-/var/backups/plategrid/dumps}"
RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-30}"
DB_URL="${MIGRATION_DATABASE_URL:-postgresql://postgres:${POSTGRES_PASSWORD:?POSTGRES_PASSWORD required}@127.0.0.1:5432/${POSTGRES_DB:-plategrid}}"

notify_failure() {
  local exit_code="$?"
  if [ -n "${ALERT_WEBHOOK_URL:-}" ] && command -v curl >/dev/null 2>&1; then
    curl -sS -X POST "${ALERT_WEBHOOK_URL}" \
      -H "Content-Type: application/json" \
      -d "{\"event\":\"plategrid_backup_failed\",\"exit_code\":${exit_code}}" >/dev/null || true
  fi
}
trap notify_failure ERR

mkdir -p "${OUTPUT_DIR}"

RESULT_JSON="$(
  python3 "${SCRIPT_DIR}/pg_backup_dr.py" backup-dump \
    --db-url "${DB_URL}" \
    --output-dir "${OUTPUT_DIR}"
)"

echo "${RESULT_JSON}"

ARCHIVE_PATH="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["archive_path"])' "${RESULT_JSON}")"
MANIFEST_PATH="$(python3 -c 'import json,sys; print(json.loads(sys.argv[1])["manifest_path"])' "${RESULT_JSON}")"

if [ -n "${R2_BUCKET_URI:-}" ] && command -v aws >/dev/null 2>&1; then
  ENDPOINT_ARGS=()
  if [ -n "${AWS_ENDPOINT_URL:-}" ]; then
    ENDPOINT_ARGS=(--endpoint-url "${AWS_ENDPOINT_URL}")
  fi
  aws s3 cp "${ARCHIVE_PATH}" "${R2_BUCKET_URI%/}/dumps/$(basename "${ARCHIVE_PATH}")" "${ENDPOINT_ARGS[@]}" --only-show-errors
  aws s3 cp "${MANIFEST_PATH}" "${R2_BUCKET_URI%/}/dumps/$(basename "${MANIFEST_PATH}")" "${ENDPOINT_ARGS[@]}" --only-show-errors
fi

# Retain last N days of encrypted dumps locally
find "${OUTPUT_DIR}" -type f \( -name '*.dump.enc' -o -name '*.meta.json' \) -mtime +"${RETENTION_DAYS}" -delete
