#!/usr/bin/env bash
# PostgreSQL archive_command handler for continuous encrypted WAL archiving (PITR):
#   archive_command = '/var/lib/postgresql/scripts/wal_archive.sh "%p" "%f"'
set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "Usage: $0 <wal_full_path> <wal_filename>" >&2
  exit 64
fi

WAL_SRC="$1"
WAL_NAME="$2"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WAL_DIR="${BACKUP_WAL_DIR:-/var/lib/postgresql/wal_archive}"

python3 "${SCRIPT_DIR}/pg_backup_dr.py" archive-wal \
  --src "${WAL_SRC}" \
  --name "${WAL_NAME}" \
  --wal-dir "${WAL_DIR}" >/dev/null

if [ -n "${R2_BUCKET_URI:-}" ] && command -v aws >/dev/null 2>&1; then
  ENDPOINT_ARGS=()
  if [ -n "${AWS_ENDPOINT_URL:-}" ]; then
    ENDPOINT_ARGS=(--endpoint-url "${AWS_ENDPOINT_URL}")
  fi
  aws s3 cp "${WAL_DIR}/${WAL_NAME}.wal.enc" "${R2_BUCKET_URI%/}/wal/${WAL_NAME}.wal.enc" "${ENDPOINT_ARGS[@]}" --only-show-errors
fi
