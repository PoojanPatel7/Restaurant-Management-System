#!/usr/bin/env bash
# Automated Restore-Verification Drill Script:
# Decrypts latest (or specified) AES-256-GCM pg_dump archive, restores into an
# isolated ephemeral PostgreSQL cluster, and verifies FORCE RLS, triggers, and
# cryptographic SHA-256 hash-chain integrity across every tenant's audit_logs.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DUMP_DIR="${BACKUP_DUMP_DIR:-/var/backups/plategrid/dumps}"
TARGET_ARCHIVE="${1:-}"

if [ -z "${TARGET_ARCHIVE}" ]; then
  TARGET_ARCHIVE="$(find "${DUMP_DIR}" -maxdepth 1 -type f -name '*.dump.enc' | sort -r | head -n 1 || true)"
fi

if [ -z "${TARGET_ARCHIVE}" ] || [ ! -f "${TARGET_ARCHIVE}" ]; then
  echo "No encrypted backup archive (*.dump.enc) found in ${DUMP_DIR}" >&2
  exit 1
fi

python3 "${SCRIPT_DIR}/pg_backup_dr.py" restore-verify \
  --archive "${TARGET_ARCHIVE}"
