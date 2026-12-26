# PlateGrid Cloud — Production Deployment & Disaster Recovery (`infra/`)

This directory contains production containerization, reverse proxy, Cloudflare WAF guidance, and authenticated encrypted PostgreSQL backup/PITR tooling.

## Directory Contents

- [Dockerfile](Dockerfile) — Multi-stage production API image (`python:3.12-slim`, non-root user `plategrid` `10001:10001`, `/readyz` healthcheck, bundles `backend/` and `web_guest/`).
- [docker-entrypoint.sh](docker-entrypoint.sh) — Runs `alembic upgrade head` (when `RUN_MIGRATIONS=true`) and launches `uvicorn` with trusted proxy headers.
- [Dockerfile.postgres](Dockerfile.postgres) — `postgres:16-alpine` extended with `python3`, `py3-cryptography`, `py3-psycopg`, and `aws-cli` so WAL archiving runs client-side AES-256-GCM encryption inside the DB container.
- [docker-compose.prod.yml](docker-compose.prod.yml) — Production stack (`postgres` with `wal_level=replica` & `archive_timeout=60`, `pgbouncer` transaction pool, `redis` AOF, hardened read-only non-root `api`, `caddy` TLS reverse proxy).
- [Caddyfile](Caddyfile) — TLS & HSTS reverse proxy for `api.<domain>` and `order.<domain>`.
- [.env.prod.example](.env.prod.example) — Required production secrets template.
- [cloudflare_waf_guide.md](cloudflare_waf_guide.md) — Exact Cloudflare SSL, WAF, rate-limiting, cache-bypass, Turnstile, and R2 lifecycle configuration.
- [backup/pg_backup_dr.py](backup/pg_backup_dr.py) — Cross-platform CLI for AES-256-GCM encrypted `pg_dump`, WAL segment encryption/decryption, isolated restore verification (`FORCE RLS`, triggers, `audit_logs` SHA-256 chain).
- [backup/backup_encrypted.sh](backup/backup_encrypted.sh), [backup/wal_archive.sh](backup/wal_archive.sh), [backup/wal_restore.sh](backup/wal_restore.sh), [backup/restore_verify.sh](backup/restore_verify.sh) — POSIX shell cron & PostgreSQL PITR hooks.

## Production Boot Commands

```bash
cp infra/.env.prod.example infra/.env
# Edit infra/.env and replace all cryptographic secrets, DB passwords, and R2 credentials
docker compose --env-file infra/.env -f infra/docker-compose.prod.yml up -d --build
```

## Cron Schedule (Host VPS or Off-box Runner)

```cron
# Nightly 04:00 IST (22:30 UTC) encrypted custom dump + R2 offsite upload
30 22 * * * set -a && . /opt/plategrid/infra/.env && set +a && /opt/plategrid/infra/backup/backup_encrypted.sh >> /var/log/plategrid-backup.log 2>&1

# Weekly Sunday 05:00 IST automated isolated restore & hash-chain drill
30 23 * * 6 set -a && . /opt/plategrid/infra/.env && set +a && /opt/plategrid/infra/backup/restore_verify.sh >> /var/log/plategrid-restore-drill.log 2>&1
```

## Manual PITR Drill (Point-In-Time Recovery)

1. Restore latest base backup or snapshot into a clean `$PGDATA_RECOVERY` directory.
2. Touch `$PGDATA_RECOVERY/recovery.signal` and append to `$PGDATA_RECOVERY/postgresql.auto.conf`:
   ```ini
   restore_command = '/opt/plategrid/infra/backup/wal_restore.sh "%f" "%p"'
   recovery_target_time = '2026-12-26 09:00:00+05:30'
   recovery_target_action = 'promote'
   ```
3. Start PostgreSQL and verify tenant `audit_logs` via `GET /api/v1/logs/verify-chain` or `python3 infra/backup/pg_backup_dr.py restore-verify`.
