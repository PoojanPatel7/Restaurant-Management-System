#!/usr/bin/env bash
# PostgreSQL restore_command handler for Point-In-Time Recovery (PITR):
#   restore_command = '/var/lib/postgresql/scripts/wal_restore.sh "%f" "%p"'
set -euo pipefail

if [ "$#" -lt 2 ]; then
  echo "Usage: $0 <wal_filename> <wal_dest_path>" >&2
  exit 64
fi

WAL_NAME="$1"
WAL_DEST="$2"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WAL_DIR="${BACKUP_WAL_DIR:-/var/lib/postgresql/wal_archive}"

python3 "${SCRIPT_DIR}/pg_backup_dr.py" restore-wal \
  --name "${WAL_NAME}" \
  --dest "${WAL_DEST}" \
  --wal-dir "${WAL_DIR}" >/dev/null
