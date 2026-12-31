#!/usr/bin/env bash
# Nightly Ephemeral Database Retention & Pruning Job (04:30 IST = 23:00 UTC)
# Crontab entry:
#   0 23 * * * /opt/plategrid/infra/backup/prune_db.sh >> /var/log/plategrid-prune.log 2>&1
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
BACKEND_DIR="${REPO_ROOT}/backend"

cd "${BACKEND_DIR}"
if [ -x "${BACKEND_DIR}/.venv/bin/python" ]; then
  exec "${BACKEND_DIR}/.venv/bin/python" -m app.core.maintenance
fi
exec python3 -m app.core.maintenance
