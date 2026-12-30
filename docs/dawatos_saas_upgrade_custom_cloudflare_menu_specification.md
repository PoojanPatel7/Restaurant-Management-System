# DawatOS / PlateGrid — SaaS Registration, Custom Cloudflare Menu & Free-to-Paid Blueprint

**Target Market:** Ahmedabad, Gujarat & Pan-India Multi-Tenant Restaurant POS  
**Core Workflow:** Website Registration → PC & Phone Login → Custom Cloudflare Pages Menu URL → Live PostgreSQL/FastAPI Sync  
**Hosting Path:** ₹0/month Free Testing (Cloudflare Pages + Render Free + Supabase Free Mumbai) → Zero-Downtime Paid Production (AWS Lightsail Mumbai / Supabase Pro + Cloudflare R2)

---

## 1. Current Codebase Gaps Closed by This Upgrade

1. **Self-Serve Website Registration & Direct Owner Login:** Adds `POST /api/v1/public/register` and `POST /api/v1/auth/owner-login` so owners who register on your website can sign straight into their Counter PC and phone with email + password (auto-pairing the device), while keeping `/pair` and 4-digit Quick PINs for staff.
2. **Custom Cloudflare-Hosted Menu URL:** Adds `custom_menu_url`, `menu_url_mode`, and `allowed_menu_origins` on `restaurants`. When a restaurant pastes the Cloudflare Pages URL you build for them, QR Studio and printable PDFs automatically switch to `{custom_menu_url}/?r={slug}&t={code}&sig={sig}`.
3. **Cross-Origin Guest Auth (iOS Safari Fix):** Accepts either the `HttpOnly` `pg_guest_session` cookie **or** `Authorization: Bearer <guest_token>` (returned from `POST /join`), plus dynamic per-tenant CORS origin allowlisting so custom `*.pages.dev` or custom domains work seamlessly on iOS Safari and Android Chrome.
4. **Supabase Free Transaction Pooler Support:** Adds `DB_POOLER_MODE=transaction` in `backend/app/db/session.py` (`statement_cache_size=0`, bounded pool) so the exact same backend runs cleanly on Supabase Free port `6543` and switches to direct Postgres on Lightsail via `.env` only.
5. **Ahmedabad Kitchen Dietary Tags (`prepTags`):** Preserves `Jain`, `Swaminarayan`, `No Onion/Garlic`, and spice-level chips through `billing_engine.py`, KOT creation, and KDS display.

---

## 2. Database Upgrade (`alembic` Migration `0002`)

Do **not** modify `backend/alembic/versions/20261225_0001_initial_schema.py`. Add `backend/alembic/versions/20261229_0002_saas_signup_and_custom_menu.py` with the following schema:

```sql
-- ============================================================================
-- 1. EXTEND restaurants FOR SELF-SERVE SIGNUP, GUJARAT DEFAULTS & CLOUDFLARE MENU URL
-- ============================================================================
ALTER TABLE restaurants
    ADD COLUMN owner_email           TEXT,
    ADD COLUMN owner_phone           TEXT NOT NULL DEFAULT '',
    ADD COLUMN city                  TEXT NOT NULL DEFAULT 'Ahmedabad',
    ADD COLUMN state_code            CHAR(2) NOT NULL DEFAULT '24',
    ADD COLUMN custom_menu_url       TEXT,
    ADD COLUMN menu_url_mode         TEXT NOT NULL DEFAULT 'platform_default'
        CHECK (menu_url_mode IN ('platform_default', 'custom_cloudflare')),
    ADD COLUMN allowed_menu_origins  TEXT[] NOT NULL DEFAULT '{}',
    ADD COLUMN onboarding_step       TEXT NOT NULL DEFAULT 'registered'
        CHECK (onboarding_step IN ('registered', 'device_paired', 'menu_linked', 'live')),
    ADD COLUMN plan_tier             TEXT NOT NULL DEFAULT 'trial'
        CHECK (plan_tier IN ('trial', 'starter', 'pro', 'enterprise')),
    ADD COLUMN grace_until           TIMESTAMPTZ;

CREATE UNIQUE INDEX uq_restaurants_owner_email
    ON restaurants (lower(owner_email))
    WHERE owner_email IS NOT NULL;

-- ============================================================================
-- 2. EXTEND users FOR DIRECT OWNER EMAIL LOGIN (PC / PHONE WITHOUT PAIRING CODE)
-- ============================================================================
ALTER TABLE users
    ADD COLUMN email     TEXT,
    ADD COLUMN is_owner  BOOLEAN NOT NULL DEFAULT FALSE;

CREATE UNIQUE INDEX uq_users_owner_email_global
    ON users (lower(email))
    WHERE email IS NOT NULL AND is_owner = TRUE;

-- ============================================================================
-- 3. PUBLIC SIGNUP VERIFICATIONS (PRE-TENANT ANTI-ABUSE / OTP TABLE)
-- ============================================================================
CREATE TABLE signup_verifications (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    email           TEXT NOT NULL,
    phone           TEXT NOT NULL DEFAULT '',
    otp_hash        TEXT NOT NULL,
    restaurant_name TEXT NOT NULL,
    city            TEXT NOT NULL DEFAULT 'Ahmedabad',
    attempts        INT NOT NULL DEFAULT 0,
    expires_at      TIMESTAMPTZ NOT NULL,
    verified_at     TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_signup_verif_email_created
    ON signup_verifications (lower(email), created_at DESC);

-- ============================================================================
-- 4. SAAS SUBSCRIPTION & PAYMENT LEDGER (RLS-PROTECTED PER TENANT)
-- ============================================================================
CREATE TABLE tenant_subscriptions (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id       UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    plan_code           TEXT NOT NULL CHECK (plan_code IN ('free_trial','starter_yearly','pro_yearly','custom')),
    billing_cycle       TEXT NOT NULL CHECK (billing_cycle IN ('trial','monthly','yearly')),
    amount_inr          NUMERIC(12,2) NOT NULL DEFAULT 0,
    gst_amount_inr      NUMERIC(12,2) NOT NULL DEFAULT 0,
    status              TEXT NOT NULL CHECK (status IN ('active','grace','expired','cancelled')),
    payment_provider    TEXT NOT NULL DEFAULT 'manual_upi' CHECK (payment_provider IN ('trial','manual_upi','razorpay','bank_transfer')),
    provider_payment_id TEXT,
    notes               TEXT NOT NULL DEFAULT '',
    starts_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
    ends_at             TIMESTAMPTZ NOT NULL,
    grace_ends_at       TIMESTAMPTZ NOT NULL,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_tenant_subs_tenant_end
    ON tenant_subscriptions (restaurant_id, ends_at DESC);

ALTER TABLE tenant_subscriptions ENABLE ROW LEVEL SECURITY;
ALTER TABLE tenant_subscriptions FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_iso_tenant_subscriptions ON tenant_subscriptions
    USING (restaurant_id = NULLIF(current_setting('app.restaurant_id', true), '')::uuid)
    WITH CHECK (restaurant_id = NULLIF(current_setting('app.restaurant_id', true), '')::uuid);

GRANT SELECT, INSERT, UPDATE, DELETE ON signup_verifications, tenant_subscriptions TO plategrid_app;
```

---

## 3. Free-to-Paid Infrastructure Matrix

| Layer | Free Testing Phase (₹0/mo) | Paid Production Phase (₹1,000–₹2,800/mo) | Cutover Effort |
| :--- | :--- | :--- | :--- |
| **Website & Custom Menus** | Cloudflare Pages Free | Cloudflare Pages Free | None (already production-grade) |
| **FastAPI Backend** | Render Free Web Service | AWS Lightsail Mumbai (`$12/mo`) | Flip 1 DNS record (`api.plategrid.in`) |
| **PostgreSQL 16** | Supabase Free Mumbai (`DB_POOLER_MODE=transaction`) | Lightsail Postgres 16 or Supabase Pro (`DB_POOLER_MODE=direct`) | `pg_dump` → `pg_restore` (~15 mins) |
| **Backups** | Manual JSON + Supabase daily | Encrypted `pg_dump` + WAL to Cloudflare R2 | Enable R2 env vars |

---

## 4. Production AI Agent Prompt (Copy & Paste)

```markdown
# Role & Mission
You are a Principal Full-Stack Systems Architect & Senior FastAPI / PostgreSQL / Flutter Engineer.
Your mission is to upgrade the existing **PlateGrid / DawatOS** repository to support:
1. **Self-Serve Restaurant Website Registration** (`POST /api/v1/public/register`) + **Direct Owner Login on PC & Phone** (`POST /api/v1/auth/owner-login`) alongside existing Staff Terminal Pairing & Quick-PIN auth.
2. **Custom Cloudflare-Hosted Menu URL Flow:** We build & host a restaurant's menu on Cloudflare Pages and give them the URL; they save it inside their POS (`restaurants.custom_menu_url`), QR Studio & PDFs immediately generate signed table QRs pointing to that URL, and the hosted menu fetches live menu/prices/stock and submits 4-digit-PIN-verified orders straight to FastAPI + PostgreSQL (working reliably across iOS Safari & Android).
3. **Zero-Trouble Free-to-Paid Portability:** Runs cleanly on **Supabase Free Mumbai (Transaction Pooler) + Render Free + Cloudflare Pages Free** during testing, and upgrades to **AWS Lightsail Mumbai / Supabase Pro + Cloudflare R2** via `.env` + DNS flip with zero code changes.

---

## Mandatory First Step — Read These Exact Repo Files Before Editing
- `backend/alembic/versions/20261225_0001_initial_schema.py`
- `backend/app/db/models.py`
- `backend/app/db/session.py`
- `backend/app/config.py`
- `backend/app/main.py`
- `backend/app/core/deps.py`
- `backend/app/core/sync_helper.py`
- `backend/app/core/billing_engine.py`
- `backend/app/routers/auth.py`
- `backend/app/routers/config.py`
- `backend/app/routers/public_qr.py`
- `backend/app/routers/ws_routes.py`
- `web_guest/index.html`, `web_guest/app.js`, `web_guest/styles.css`
- `lib/core/models/restaurant_config.dart`, `lib/core/models/order_models.dart`
- `lib/features/profile/restaurant_profile_screen.dart`
- `lib/features/tables/qr_studio_screen.dart`, `lib/features/tables/qr_pdf_service.dart`
- `lib/features/accounts/login_screen.dart`
- `lib/features/cloud_sync/cloud_sync_service.dart`

---

## Non-Negotiable Constraints
- **DO NOT** rewrite or break `20261225_0001_initial_schema.py`; add a new Alembic migration `0002`.
- **DO NOT** use Supabase Auth, Supabase Realtime, Firebase/Firestore, or vendor-specific SDKs for live menu/POS state. Keep PostgreSQL + FastAPI as the single source of truth.
- **DO NOT** break or alter existing Flutter Desktop (`>= 1024px`) layouts (`MASTER.md`).
- **DO NOT** relax RLS (`FORCE ROW LEVEL SECURITY` + `plategrid_app` least-privilege role), voided-bill immutability, double-billing unique constraints, or server-authoritative GST calculations.

---

## Phased Execution Plan (Complete, Test, and Pause at Each Gate)

### Phase 1: Alembic Migration `0002`, Models & Free-to-Paid DB Pooler (`backend/`)
1. **Alembic Migration `backend/alembic/versions/20261229_0002_saas_signup_and_custom_menu.py`:**
   - Extend `restaurants` with: `owner_email` (unique lower index), `owner_phone`, `city` (default `'Ahmedabad'`), `state_code` (`CHAR(2)` default `'24'`), `custom_menu_url` (nullable `TEXT`), `menu_url_mode` (`'platform_default'` | `'custom_cloudflare'`), `allowed_menu_origins` (`TEXT[]` default `'{}'`), `onboarding_step` (`'registered'` | `'device_paired'` | `'menu_linked'` | `'live'`), `plan_tier` (`'trial'` | `'starter'` | `'pro'` | `'enterprise'`), and `grace_until`.
   - Extend `users` with: `email` (nullable `TEXT`) and `is_owner` (`BOOLEAN` default `false`), plus unique partial index on `lower(email) WHERE email IS NOT NULL AND is_owner = TRUE`.
   - Create `signup_verifications` (pre-tenant email/phone OTP anti-abuse table) and `tenant_subscriptions` (with `FORCE ROW LEVEL SECURITY` policy `tenant_iso_tenant_subscriptions` matching `0001` and least-privilege `GRANT` to `plategrid_app`).
   - Update SQLAlchemy models in `backend/app/db/models.py` to match 1:1.
2. **Supabase Free Pooler & Direct Postgres Compatibility (`backend/app/config.py`, `backend/app/db/session.py`):**
   - Add `db_pooler_mode: Literal["direct", "transaction"] = "direct"`, `db_pool_size: int = 10`, `db_max_overflow: int = 10`, and `platform_admin_api_key: str = ""` to `Settings`.
   - In `create_engine_and_sessionmaker`, when `db_pooler_mode == "transaction"`, pass `connect_args={"statement_cache_size": 0, "prepared_statement_cache_size": 0}` and bounded pool sizes so Supabase Transaction Pooler (port `6543`) works cleanly without `DuplicatePreparedStatementError`.
3. **Preserve Ahmedabad Dietary Prep Tags (`backend/app/core/billing_engine.py`):**
   - In `resolve_authoritative_items`, validate and preserve `prepTags` (list of up to 6 sanitized strings such as `Jain`, `Swaminarayan`, `No Onion/Garlic`, `Less Spicy`, `Extra Spicy`) on every resolved line item so KOTs and KDS display them cleanly.
4. **Gate 1:** Run Alembic upgrade + downgrade + upgrade check and existing `pytest` suite (`backend/tests/`). Report results and pause for approval.

---

### Phase 2: Website Registration, Direct Owner Login & Custom Cloudflare Menu Backend (`backend/`)
1. **Self-Serve Website Registration (`backend/app/routers/registration.py`, wired in `main.py`):**
   - `POST /api/v1/public/register`: Rate-limited per IP (5 signups / hour). Accepts `restaurant_name`, `owner_name`, `email`, `phone`, `password` (min 8 chars), `pin` (4–6 digits, rejecting weak PINs), `city` (default `'Ahmedabad'`), `gstin` (optional Indian GSTIN format check).
   - Atomically creates:
     - `restaurants` row with URL-safe unique `slug`, unique human-friendly `pairing_code` (e.g. `PG-AHM-XXXX`), 256-bit `qr_signing_secret`, `subscription_status='trial'`, `plan_tier='trial'`, `subscription_expires_at = now + 14 days`, `grace_until = now + 21 days`.
     - `restaurant_counters` row initialized at `1`.
     - Owner `users` row (`role='admin'`, `is_owner=True`, `email=email`, Argon2id hashed password & PIN, full admin permissions).
     - `tenant_subscriptions` row (`plan_code='free_trial'`, `status='active'`).
     - Starter dining tables (`T01`–`T04` in `Main Hall`) + starter category so the owner sees a working POS immediately.
   - Returns `restaurant`, `pairing_code`, `owner`, and initial `access_token` + `refresh_token`.
2. **Direct Owner Login for PC & Phone (`backend/app/routers/auth.py`):**
   - `POST /api/v1/auth/owner-login`: Accepts `email`, `password`, `device_id`, `device_name`, `platform`. Looks up the active owner across tenants safely (rate-limited with progressive lockout), auto-pairs the PC/phone into `paired_devices`, returns `restaurant`, `pairing_code`, `staff_directory`, `access_token`, and `refresh_token`. Keep existing `/pair`, `/auth/pin`, and `/auth/login` intact.
3. **Custom Cloudflare Menu URL + Dynamic CORS + Cross-Origin Guest Auth:**
   - Extend `ConfigUpdateRequest` (`backend/app/schemas/catalog.py`) and `PUT /api/v1/config` (`backend/app/routers/config.py`) to accept `custom_menu_url` and `menu_url_mode`:
     - Strictly validate `custom_menu_url`: must be `https://`, valid public hostname (block `javascript:`, `data:`, `file:`, private IPs/localhost in production), no query/fragment, trimmed trailing slash.
     - Automatically derive its origin (`scheme://host[:port]`) and store in `restaurants.allowed_menu_origins`.
     - When `custom_menu_url` is set and `menu_url_mode == 'custom_cloudflare'`, advance `onboarding_step` to `'menu_linked'`.
   - Update `serialize_restaurant_public` and `serialize_table_fields` (`backend/app/core/sync_helper.py`):
     - Include `owner_email`, `city`, `state_code`, `custom_menu_url`, `menu_url_mode`, `onboarding_step`, `plan_tier`, `pairing_code` (for admin/manager config responses).
     - When `custom_menu_url` is configured and active, generate `qr_url` as `{custom_menu_url}/?r={slug}&t={code}&sig={sig}`; otherwise fall back to `{public_order_base_url}/r/{slug}/t/{code}?sig={sig}`.
   - **Cross-Origin Guest Auth (Fixes iOS Safari on `*.pages.dev`):**
     - In `backend/app/routers/public_qr.py`, `POST /join` continues setting the `HttpOnly` cookie AND ALSO returns `"guest_token": guest_cookie` in the JSON body.
     - In `backend/app/core/deps.py` (`get_current_guest`), accept EITHER `request.cookies.get("pg_guest_session")` OR `Authorization: Bearer <guest_token>` header.
     - In `backend/app/routers/ws_routes.py` (`/ws/public`), accept guest session auth via EITHER cookie OR `?guest_token=` query param / first-frame `AUTH` message.
     - In `backend/app/main.py`, add a cached dynamic CORS origin checker permitting `settings.cors_allowed_origins` PLUS any origin in `restaurants.allowed_menu_origins` (60s TTL + immediate invalidation on config update).
4. **Platform Admin Endpoints (`backend/app/routers/platform_admin.py`):**
   - Protected by constant-time `X-Platform-Admin-Key` header (disabled if `PLATFORM_ADMIN_API_KEY` is empty).
   - `GET /api/v1/platform/restaurants`
   - `PATCH /api/v1/platform/restaurants/{restaurant_id}/menu-url`
   - `POST /api/v1/platform/restaurants/{restaurant_id}/subscription`
5. **Gate 2:** Add `backend/tests/test_saas_signup_and_custom_menu.py` covering signup, duplicate email rejection, owner login auto-pairing, custom menu URL validation/SSRF rejection, `qr_url` switching, dynamic CORS, and cross-origin `Bearer <guest_token>` PIN join -> order -> post-settlement revocation. Run full `pytest` suite and pause.

---

### Phase 3: Cloudflare-Deployable Guest Menu Bundle (`web_guest/`) & Cleanup
1. Upgrade `web_guest/` so the exact same static bundle can be deployed **either** as the shared platform menu OR as a per-restaurant custom Cloudflare Pages deployment (`?r=gulmohar&t=T04&sig=...` with optional `config.json` overriding `apiBaseUrl`, `restaurantSlug`, brand colors, and logo).
2. Add `web_guest/_headers` (strict CSP allowing configured `apiBaseUrl` + `wss:`, HSTS, `X-Frame-Options: DENY`) and `web_guest/_redirects`.
3. Update `web_guest/app.js` to:
   - Read `slug`, `code`, `sig` from either `/r/{slug}/t/{code}` OR `?r=...&t=...&sig=...` (falling back to `config.json`).
   - Store `guest_token` in `sessionStorage` and attach `Authorization: Bearer <guest_token>` when cross-origin.
   - Show a friendly cold-start retry banner if the free testing API takes >3s to wake.
   - Keep the mandatory **"Check Your Order"** modal (with *"Already Ordered on Table Txx"*, inline `-`/`+`/remove, `Jain` / `Swaminarayan` / `No Onion/Garlic` prep tag chips, warning copy, and **7-second Cancel & Edit countdown**).
4. Verify whether `customer_web/` is still referenced anywhere before removing or archiving it.
5. **Gate 3:** Verify `test_web_guest_e2e.py` passes for both same-origin and cross-origin token flows; pause for approval.

---

### Phase 4: Flutter POS Integration (`lib/`) & Free-to-Paid Deployment Blueprint (`infra/`)
1. **Flutter Models & Sync (`lib/core/models/restaurant_config.dart`, `order_models.dart`, `lib/features/cloud_sync/`):**
   - Add `customMenuUrl`, `menuUrlMode`, `city`, `stateCode`, `ownerEmail`, `onboardingStep`, `planTier` to `RestaurantConfig`.
   - Add `prepTags` (`List<String>`, default `const []`) to `OrderLineItem` and surface 1-tap `Jain` / `Swaminarayan` / `No Onion/Garlic` chips in `WaiterKotCartPanel` + high-contrast pills in `KdsTicketCard`.
   - Add `ownerLogin(email, password)` to `CloudSyncService` so an owner who registered on the website can sign directly into their Counter PC or phone on `LoginScreen`.
2. **Hosted Menu URL Setting & QR Studio (`lib/features/profile/restaurant_profile_screen.dart`, `lib/features/tables/qr_studio_screen.dart`, `qr_pdf_service.dart`):**
   - Add a **"Hosted Menu URL (Cloudflare)"** card in Restaurant Profile / Settings where the restaurant pastes the Cloudflare menu URL we provide, tests/verifies it, and saves it via `PUT /api/v1/config`.
   - Update `QrStudioScreen` & `QrPdfService` to prefer the server-returned `table.qrUrl` (or compute from `config.customMenuUrl` when set) so printed QR standees immediately point to the restaurant's Cloudflare menu.
3. **Free-Test & Paid-Production Infra (`infra/`, `render.yaml`):**
   - Add root `render.yaml` for 1-click Render Free Web Service deployment (`DB_POOLER_MODE=transaction`).
   - Add `infra/.env.free-test.example`, `infra/.env.prod-lightsail.example`, and `infra/scripts/migrate_free_to_paid.sh` (`pg_dump` from Supabase Free -> `pg_restore` into Lightsail Mumbai + row count & audit hash-chain verification).
   - Update `infra/README.md` with step-by-step commands for Free Testing (₹0/mo) and the 15-minute cutover to Paid Production.
4. **Gate 4:** Run `flutter analyze`, `flutter test`, and backend `pytest`. Confirm zero warnings, zero desktop (`>= 1024px`) layout regressions, and output a final summary of all modified/created files and exact commands to deploy the free test environment.

---

## Working Rules
- Never hardcode secrets, API keys, or `*.onrender.com` / `*.pages.dev` URLs in app source code.
- Never log passwords, PINs, refresh tokens, `guest_token`, or `qr_signing_secret`.
- Run tests at every phase gate, fix all failures immediately, summarize exact changes, and wait for my confirmation before starting the next phase.

Begin now by reading the mandatory files listed above, confirming your Phase 1 plan, and implementing Phase 1.
```