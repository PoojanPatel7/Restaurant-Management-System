# PlateGrid / DawatOS Deployment Blueprint

PlateGrid runs identically on both:
- **Free Test Stack (₹0/month):** Render Free + Supabase Free (Mumbai) + Cloudflare Pages Free
- **Paid Production Stack:** AWS Lightsail (Mumbai) / Supabase Pro + Cloudflare Pages + Cloudflare R2

Switching between them requires only `.env` updates and a DNS flip — **zero application code changes**.

---

## Option A: Free Test Deployment (₹0/month)

1. **Create Supabase Free Project (Mumbai — `ap-south-1`):**
   - Copy the **Transaction Pooler** URI (port `6543`, prefixed with `postgresql+asyncpg://...&ssl=require` -> `postgresql+asyncpg://...?ssl=require`).
   - Copy the **Session Pooler** URI (port `5432`, prefixed with `postgresql+asyncpg://...?ssl=require`) for `MIGRATION_DATABASE_URL` and CLI migrations (works over IPv4 without Supabase's paid IPv4 add-on).
   - Run initial migrations locally against your Supabase DB:
     ```bash
     cd backend
     MIGRATION_DATABASE_URL="postgresql+asyncpg://postgres.<ref>:<pass>@aws-0-ap-south-1.pooler.supabase.com:5432/postgres?ssl=require" alembic upgrade head
     ```

2. **Deploy FastAPI Backend on Render Free (1-Click Blueprint):**
   - Connect this repository on Render (`New -> Blueprint`) using root [`render.yaml`](../render.yaml).
   - Populate secrets using [`infra/.env.free-test.example`](./.env.free-test.example):
     - `DATABASE_URL` (Supabase port `6543` Transaction Pooler with `DB_POOLER_MODE=transaction`)
     - `PUBLIC_ORDER_BASE_URL` (your Cloudflare Pages guest menu URL, e.g. `https://order.dawatos.in`)
     - `CORS_ALLOWED_ORIGINS` (comma-separated allowed web origins, including **both** your `web_portal` origin and `web_guest` origin, e.g. `https://portal.dawatos.in,https://order.dawatos.in`)
     - `PLATFORM_ADMIN_API_KEY` (required by `/admin.html` Founder Console; never commit to git)
   - Verify health: `GET https://<your-render-service>/readyz` returns `200 {"status":"ready"}`.

3. **Deploy SaaS Portal (`web_portal/`) & Guest Menu (`web_guest/`) on Cloudflare Pages Free:**
   - **Self-Serve Portal & Founder Console (`web_portal/`):**
     - Set `apiBaseUrl`, `defaultMenuBaseUrl`, optional `turnstileSiteKey`, and Windows/Android download links in [`web_portal/config.json`](../web_portal/config.json).
     - Deploy directly to Cloudflare Pages Free (Framework preset: `None`, Build command: empty, Build output directory: `web_portal`):
       ```bash
       npx wrangler pages deploy web_portal --project-name dawatos-portal
       ```
     - Add the deployed portal domain (e.g. `https://portal.dawatos.in` or `https://dawatos-portal.pages.dev`) to `CORS_ALLOWED_ORIGINS` on the FastAPI backend so Owner Login, Registration, Password Reset, and `/admin.html` work seamlessly across origins.
   - **Shared / Dedicated Guest Menu (`web_guest/`):**
     - Deploy the `web_guest/` folder directly (`npx wrangler pages deploy web_guest --project-name dawatos-order`) for the shared platform menu or any restaurant's dedicated menu (`https://<restaurant>-menu.pages.dev`).
     - Set `apiBaseUrl` in [`web_guest/config.json`](../web_guest/config.json) (plus optional `restaurantSlug`, `themeColors`) and update the CSP `connect-src` host in [`web_guest/_headers`](../web_guest/_headers).
     - Save the resulting `https://...` URL inside the restaurant's POS (`Restaurant Profile -> Hosted Menu URL (Cloudflare)`), Owner Portal Dashboard, or Platform Admin Console (`/admin.html` -> `PATCH /api/v1/platform/restaurants/{id}/menu-url`).

---

## Option B: Paid Production & 15-Minute Cutover (`ap-south-1` Lightsail / Supabase Pro)

1. **Provision Lightsail Mumbai / Docker Compose Stack:**
   - Copy [`infra/.env.prod-lightsail.example`](./.env.prod-lightsail.example) to `.env` inside `infra/`.
   - Start PostgreSQL 16 (with `plategrid_app` least-privilege role & R2 WAL archiving), PgBouncer, Redis, FastAPI, and Caddy TLS:
     ```bash
     cd infra
     docker compose -f docker-compose.prod.yml up -d
     ```
   - See [`infra/cloudflare_waf_guide.md`](./cloudflare_waf_guide.md) and [`infra/Caddyfile`](./Caddyfile) for Cloudflare DNS/WAF & reverse proxy hardening.

2. **Migrate Data Without Downtime or Lock-In:**
   - Put existing terminals in brief read-only maintenance (~2 minutes), export `SOURCE_DATABASE_URL` (Supabase Free port `5432`) and `TARGET_DATABASE_URL` (Lightsail Postgres or Supabase Pro), and execute:
     ```bash
     chmod +x infra/scripts/migrate_free_to_paid.sh
     ./infra/scripts/migrate_free_to_paid.sh
     ```
   - The script dumps/restores the full schema + RLS policies, verifies row-count parity across all 12 core tables, and validates `audit_logs` cryptographic hash-chain continuity.

3. **Cut Over DNS:**
   - Point `api.yourdomain.in` A/AAAA record in Cloudflare to your Lightsail static IP (keep SSL mode `Full (strict)`).
   - Cloudflare Pages (`web_guest`) and Flutter POS terminals continue connecting seamlessly with zero client rebuilds required.

4. **Nightly Ephemeral Database Pruning (4:30 AM IST / `0 23 * * *` UTC):**
   - Schedule [`infra/backup/prune_db.sh`](./backup/prune_db.sh) (or `python -m app.core.maintenance` / `python backend/scripts/prune_db.py`) via cron to prune expired `sync_events` (> 7 days), expired/revoked `refresh_tokens` (> 14 days), expired `pending_qr_orders` (> 7 days), and expired `signup_verifications` (> 2 days):
     ```cron
     0 23 * * * /opt/plategrid/infra/backup/prune_db.sh >> /var/log/plategrid-prune.log 2>&1
     ```
