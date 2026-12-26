# PlateGrid Cloud-First Hybrid — Production Architecture & Implementation Specification

**Version:** 2.0 (Production Release Spec)  
**Architecture:** Cloud-First Multi-Tenant Hybrid (FastAPI + PostgreSQL + Redis + Flutter Counter PC Offline Outbox)  
**Target Region:** India (`ap-south-1` / Mumbai) — GST-Compliant, Zero Guest Wi-Fi Required

---

## 1. Locked Architectural Decisions

| Area | Production Decision |
| :--- | :--- |
| **Cloud Backend (1-B)** | **Python 3.12 + FastAPI** (async), **PostgreSQL 16** (`asyncpg` + SQLAlchemy 2.0 + Alembic), **Redis 7** (WebSocket Pub/Sub, rate limits, lockouts). |
| **Multi-Tenant Staff Pairing (2)** | One-time **Terminal Pairing** (`pairing_code` e.g. `BISTRO-104` or Admin Pairing QR) persisted in `flutter_secure_storage`, followed by existing **Quick PIN / Password RBAC** login. |
| **Customer QR Ordering Gate (3-A)** | **Instant Browse-First Menu** -> **Table-Open Gate** -> **Rotating 4-Digit Table PIN** -> **Mandatory "Check Your Order" Review Sheet** -> **7-Second Undo Grace Window** -> **Direct-to-KDS** by default (auto-routed to Waiter Verify if `require_waiter_qr_approval = true` OR order exceeds `high_ticket_verify_threshold`). |
| **Counter PC Offline Mode (4)** | Local encrypted **SQLite (WAL + SQLCipher)** via `drift` on the Counter Windows PC: caches menu/tables/sessions, persists Held Bills, generates GST-compliant `OFF-` bills offline, prints locally, and drains `sync_outbox` FIFO on reconnect. |
| **Customer Web App (5-A)** | Lightweight, zero-dependency **vanilla HTML/CSS/JS** bundle (~35 KB gzipped) served at `https://order.<domain>/r/<slug>/t/<code>?sig=<hmac>` via Cloudflare edge. |

---

## 2. Production System Topology

```mermaid
flowchart TB
    subgraph Edge["Edge Shield (Cloudflare)"]
        WAF["TLS 1.3 + HSTS + WAF + DDoS<br/>Per-IP Rate Limits + Turnstile"]
    end

    subgraph Clients["4G / 5G & Broadband Terminals"]
        Guest["Guest Phone Browser<br/>https://order.plategrid.in/r/slug/t/T04"]
        Waiter["Waiter Phone / Tablet<br/>Flutter App (Mobile Data)"]
        KDS["Kitchen Display (KDS)<br/>Tablet / Monitor"]
        Owner["Owner Mobile / Web<br/>Live P&L & Reports Anywhere"]
    end

    subgraph Cloud["Cloud Core (Mumbai Region)"]
        API["FastAPI Workers (Uvicorn/Gunicorn)<br/>REST API + Tenant-Scoped WSS Hub"]
        REDIS[("Redis 7<br/>WS Pub/Sub + Rate/Lockout Buckets")]
        PGB["PgBouncer (Transaction Pool)"]
        PG[("PostgreSQL 16 (ACID + FORCE RLS)<br/>Atomic Counters + Hash-Chained Audit")]
        R2[("Cloudflare R2 / AWS S3<br/>Continuous WAL PITR + Encrypted Dumps")]
    end

    subgraph Counter["Counter Windows PC (Hybrid Offline-Safe)"]
        POS["Flutter POS App"]
        SQL[("SQLite WAL + SQLCipher<br/>Menu/Table Cache + sync_outbox + Held Bills")]
        PRN["USB / LAN Thermal Printer<br/>58mm / 80mm Auto-Print"]
        POS <--> SQL
        POS --> PRN
    end

    Guest & Waiter & KDS & Owner --> WAF
    POS <-->|"HTTPS / WSS + FIFO Outbox Drain"| WAF
    WAF --> API
    API <--> REDIS
    API --> PGB --> PG
    PG --> R2
```

### Non-Negotiable Production Invariants
1. **Tenant Isolation at DB Level:** Every staff JWT carries `sub` (user_id), `rid` (restaurant_id), `role`, and `jti`. Every database transaction executes `SET LOCAL app.restaurant_id = '<rid>'` before running queries, enforced by PostgreSQL `FORCE ROW LEVEL SECURITY`.
2. **Server-Side Financial Authority:** Clients never dictate final totals. For every order or bill, the backend re-fetches authoritative item prices, variants, add-ons, and GST slabs from PostgreSQL, enforces `max_discount_percent` RBAC caps, and computes `subtotal`, `discount_amount`, `cgst_amount`, `sgst_amount`, `total_tax`, and `grand_total`.
3. **Zero Double-Billing & Zero Duplicate KOTs:** Enforced via `UNIQUE (restaurant_id, idempotency_key)` on `kots`, `bills`, and `expenses`, plus a partial unique index `uq_active_session_bill` on `bills` so a table session can never have two non-voided bills.
4. **Immutable Financial History:** Hard `DELETE` on `bills` is disabled in production. Voided bills are locked at the database trigger level so they can never be edited or un-voided.

---

## 3. Multi-Tenant PostgreSQL 16 Schema, Triggers & RLS

### 3.1 Core DDL

```sql
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- Shared updated_at trigger function
CREATE OR REPLACE FUNCTION set_updated_at()
RETURNS TRIGGER AS $$
BEGIN
    NEW.updated_at = now();
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

-- 1. Tenants & Configuration
CREATE TABLE restaurants (
    id                           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    slug                         TEXT NOT NULL UNIQUE,
    pairing_code                 TEXT NOT NULL UNIQUE, -- e.g. BISTRO-104
    name                         TEXT NOT NULL,
    address                      TEXT NOT NULL DEFAULT '',
    phone                        TEXT NOT NULL DEFAULT '',
    gstin                        TEXT NOT NULL DEFAULT '',
    currency_symbol              TEXT NOT NULL DEFAULT '₹',
    gst_enabled_default          BOOLEAN NOT NULL DEFAULT TRUE,
    default_gst_percent          NUMERIC(5,2) NOT NULL DEFAULT 5.00,
    printer_paper_size           TEXT NOT NULL DEFAULT 'mm80'
        CHECK (printer_paper_size IN ('mm58', 'mm80', 'a4')),
    wifi_ssid                    TEXT NOT NULL DEFAULT '',
    bill_footer_note             TEXT NOT NULL DEFAULT 'Thank you for dining with us!',
    enable_customer_self_order   BOOLEAN NOT NULL DEFAULT TRUE,
    require_waiter_qr_approval   BOOLEAN NOT NULL DEFAULT FALSE,
    high_ticket_verify_threshold NUMERIC(12,2) NOT NULL DEFAULT 3000.00,
    hide_menu_when_closed        BOOLEAN NOT NULL DEFAULT FALSE,
    qr_signing_secret            TEXT NOT NULL,
    qr_key_version               INT  NOT NULL DEFAULT 1,
    subscription_status          TEXT NOT NULL DEFAULT 'active'
        CHECK (subscription_status IN ('trial', 'active', 'grace', 'suspended')),
    subscription_expires_at      TIMESTAMPTZ,
    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TRIGGER trg_restaurants_updated_at
    BEFORE UPDATE ON restaurants FOR EACH ROW EXECUTE FUNCTION set_updated_at();

-- Atomic per-restaurant sequence counters (row-locked with FOR UPDATE)
CREATE TABLE restaurant_counters (
    restaurant_id   UUID PRIMARY KEY REFERENCES restaurants(id) ON DELETE CASCADE,
    next_kot_seq    BIGINT NOT NULL DEFAULT 1,
    next_bill_seq   BIGINT NOT NULL DEFAULT 1,
    next_audit_seq  BIGINT NOT NULL DEFAULT 1,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- 2. Staff Accounts, Devices & Refresh Tokens
CREATE TABLE users (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id       UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    username            TEXT NOT NULL,
    display_name        TEXT NOT NULL,
    role                TEXT NOT NULL CHECK (role IN ('admin', 'manager', 'waiter', 'cashier', 'kitchen')),
    pin_hash            TEXT NOT NULL, -- Argon2id
    password_hash       TEXT NOT NULL, -- Argon2id
    permissions         JSONB NOT NULL DEFAULT '{}'::jsonb,
    is_active           BOOLEAN NOT NULL DEFAULT TRUE,
    token_revoked_after TIMESTAMPTZ,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (restaurant_id, username)
);

CREATE TRIGGER trg_users_updated_at
    BEFORE UPDATE ON users FOR EACH ROW EXECUTE FUNCTION set_updated_at();

CREATE TABLE paired_devices (
    id               UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id    UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    device_id        TEXT NOT NULL,
    name             TEXT NOT NULL,
    platform         TEXT NOT NULL DEFAULT 'unknown',
    is_print_host    BOOLEAN NOT NULL DEFAULT FALSE,
    auto_print_bills BOOLEAN NOT NULL DEFAULT FALSE,
    auto_print_kots  BOOLEAN NOT NULL DEFAULT FALSE,
    last_seen_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    revoked_at       TIMESTAMPTZ,
    created_at       TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (restaurant_id, device_id)
);

CREATE TABLE refresh_tokens (
    jti             UUID PRIMARY KEY,
    family_id       UUID NOT NULL, -- For refresh-token reuse detection
    restaurant_id   UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    user_id         UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    device_id       TEXT NOT NULL,
    token_hash      TEXT NOT NULL,
    expires_at      TIMESTAMPTZ NOT NULL,
    used_at         TIMESTAMPTZ,
    revoked_at      TIMESTAMPTZ,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_refresh_tokens_family ON refresh_tokens (family_id);
CREATE INDEX idx_refresh_tokens_user ON refresh_tokens (restaurant_id, user_id);

-- 3. Menu Catalog
CREATE TABLE menu_categories (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id   UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    name            TEXT NOT NULL,
    sort_order      INT  NOT NULL DEFAULT 0,
    is_active       BOOLEAN NOT NULL DEFAULT TRUE,
    updated_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE menu_items (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id     UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    category_id       UUID NOT NULL REFERENCES menu_categories(id) ON DELETE RESTRICT,
    name              TEXT NOT NULL,
    description       TEXT NOT NULL DEFAULT '',
    price             NUMERIC(12,2) NOT NULL CHECK (price >= 0),
    gst_percent       NUMERIC(5,2)  NOT NULL DEFAULT 5.00 CHECK (gst_percent >= 0 AND gst_percent <= 100),
    dietary_type      TEXT NOT NULL DEFAULT 'veg' CHECK (dietary_type IN ('veg', 'nonVeg', 'egg')),
    variants          JSONB NOT NULL DEFAULT '[]'::jsonb,
    add_ons           JSONB NOT NULL DEFAULT '[]'::jsonb,
    is_available      BOOLEAN NOT NULL DEFAULT TRUE,
    sku               TEXT NOT NULL DEFAULT '',
    prep_time_minutes INT  NOT NULL DEFAULT 12,
    sort_order        INT  NOT NULL DEFAULT 0,
    is_best_seller    BOOLEAN NOT NULL DEFAULT FALSE,
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_menu_items_tenant_cat ON menu_items (restaurant_id, category_id, sort_order);

-- 4. Tables & Sessions (Rotating 4-Digit Table PIN)
CREATE TABLE tables (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id       UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    code                TEXT NOT NULL,
    name                TEXT NOT NULL,
    zone                TEXT NOT NULL DEFAULT 'Main Hall',
    capacity            INT  NOT NULL DEFAULT 4 CHECK (capacity > 0),
    status              TEXT NOT NULL DEFAULT 'free'
        CHECK (status IN ('free', 'draftCart', 'activeSession', 'billPrinted')),
    current_session_id  UUID,
    shape               TEXT,
    layout_x            DOUBLE PRECISION,
    layout_y            DOUBLE PRECISION,
    layout_rotation_deg DOUBLE PRECISION NOT NULL DEFAULT 0,
    qr_headline         TEXT NOT NULL DEFAULT 'Scan to Order',
    qr_accent_color_hex TEXT NOT NULL DEFAULT '#0071E3',
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (restaurant_id, code)
);

CREATE TABLE table_sessions (
    session_id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id       UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    table_id            UUID NOT NULL REFERENCES tables(id) ON DELETE RESTRICT,
    table_code          TEXT NOT NULL,
    status              TEXT NOT NULL DEFAULT 'open'
        CHECK (status IN ('open', 'billing', 'closed')),
    guest_count         INT  NOT NULL DEFAULT 2 CHECK (guest_count > 0),
    customer_note       TEXT NOT NULL DEFAULT '',
    table_pin_hmac      TEXT,        -- HMAC-SHA256(pepper, rid:session_id:pin)
    table_pin_cipher    TEXT,        -- AES-GCM encrypted for active staff UI; NULL on close
    last_pin_hmac       TEXT,        -- Prevents consecutive reuse on same table
    pin_version         INT  NOT NULL DEFAULT 1,
    pin_failed_attempts INT  NOT NULL DEFAULT 0,
    pin_rotated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    token_version       INT  NOT NULL DEFAULT 1, -- Bump to revoke all guest cookies
    kot_ids             JSONB NOT NULL DEFAULT '[]'::jsonb,
    opened_by_user_id   UUID REFERENCES users(id),
    opened_by_name      TEXT NOT NULL DEFAULT '',
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    closed_at           TIMESTAMPTZ
);

CREATE UNIQUE INDEX uq_one_open_session_per_table
    ON table_sessions (restaurant_id, table_id)
    WHERE status <> 'closed';

CREATE INDEX idx_sessions_tenant_open
    ON table_sessions (restaurant_id, status, created_at DESC);

-- Optional pending guest orders when require_waiter_qr_approval=true or order > threshold
CREATE TABLE pending_qr_orders (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id     UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    idempotency_key   UUID NOT NULL,
    session_id        UUID NOT NULL REFERENCES table_sessions(session_id) ON DELETE CASCADE,
    table_id          UUID NOT NULL REFERENCES tables(id),
    table_code        TEXT NOT NULL,
    items             JSONB NOT NULL,
    estimated_total   NUMERIC(12,2) NOT NULL DEFAULT 0,
    customer_note     TEXT NOT NULL DEFAULT '',
    status            TEXT NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'approved', 'rejected', 'expired')),
    expires_at        TIMESTAMPTZ NOT NULL,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (restaurant_id, idempotency_key)
);

-- 5. KOTs, Bills, Expenses & Tamper-Evident Audit Ledger
CREATE TABLE kots (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id      UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    idempotency_key    UUID NOT NULL,
    kot_number         TEXT NOT NULL,
    session_id         UUID REFERENCES table_sessions(session_id),
    table_id           UUID REFERENCES tables(id),
    table_code         TEXT,
    source             TEXT NOT NULL CHECK (source IN ('table', 'customerSelfOrder', 'takeawayDirectBill')),
    status             TEXT NOT NULL CHECK (status IN ('newOrder', 'preparing', 'ready', 'served', 'voided')),
    items              JSONB NOT NULL,
    notes              TEXT NOT NULL DEFAULT '',
    created_by_user_id TEXT NOT NULL,
    created_by_name    TEXT NOT NULL,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    prepared_at        TIMESTAMPTZ,
    ready_at           TIMESTAMPTZ,
    served_at          TIMESTAMPTZ,
    UNIQUE (restaurant_id, idempotency_key)
);

CREATE INDEX idx_kots_tenant_status ON kots (restaurant_id, status, created_at);
CREATE INDEX idx_kots_session ON kots (restaurant_id, session_id) WHERE session_id IS NOT NULL;

CREATE TABLE bills (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id       UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    idempotency_key     UUID NOT NULL,
    bill_number         TEXT NOT NULL, -- PG-YYYYMMDD-0001 or OFF-YYYYMMDD-0001
    origin_mode         TEXT NOT NULL DEFAULT 'cloud' CHECK (origin_mode IN ('cloud', 'offline_outbox')),
    order_type          TEXT NOT NULL CHECK (order_type IN ('table', 'directCounter', 'takeaway')),
    session_id          UUID REFERENCES table_sessions(session_id),
    table_id            UUID REFERENCES tables(id),
    table_code          TEXT,
    items               JSONB NOT NULL,
    subtotal            NUMERIC(12,2) NOT NULL CHECK (subtotal >= 0),
    gst_enabled         BOOLEAN NOT NULL DEFAULT TRUE,
    cgst_amount         NUMERIC(12,2) NOT NULL DEFAULT 0,
    sgst_amount         NUMERIC(12,2) NOT NULL DEFAULT 0,
    total_tax           NUMERIC(12,2) NOT NULL DEFAULT 0,
    tax_breakdown       JSONB NOT NULL DEFAULT '{}'::jsonb,
    discount_type       TEXT NOT NULL DEFAULT 'none' CHECK (discount_type IN ('none', 'flatInr', 'percent')),
    discount_value      NUMERIC(12,2) NOT NULL DEFAULT 0,
    discount_amount     NUMERIC(12,2) NOT NULL DEFAULT 0,
    grand_total         NUMERIC(12,2) NOT NULL CHECK (grand_total >= 0),
    payment_mode        TEXT NOT NULL CHECK (payment_mode IN ('cash', 'upi', 'card', 'split')),
    payment_breakdown   JSONB NOT NULL DEFAULT '{}'::jsonb,
    cash_received       NUMERIC(12,2) NOT NULL DEFAULT 0,
    change_due          NUMERIC(12,2) NOT NULL DEFAULT 0,
    created_by_user_id  TEXT NOT NULL,
    created_by_name     TEXT NOT NULL,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_voided           BOOLEAN NOT NULL DEFAULT FALSE,
    void_reason         TEXT NOT NULL DEFAULT '',
    voided_by_user_id   TEXT,
    voided_at           TIMESTAMPTZ,
    customer_name       TEXT NOT NULL DEFAULT '',
    customer_phone      TEXT NOT NULL DEFAULT '',
    notes               TEXT NOT NULL DEFAULT '',
    UNIQUE (restaurant_id, idempotency_key),
    UNIQUE (restaurant_id, bill_number)
);

CREATE UNIQUE INDEX uq_active_session_bill
    ON bills (restaurant_id, session_id)
    WHERE session_id IS NOT NULL AND is_voided = FALSE;

CREATE INDEX idx_bills_tenant_created ON bills (restaurant_id, created_at DESC);

-- Immutability guard: voided bills can NEVER be un-voided or modified
CREATE OR REPLACE FUNCTION guard_voided_bill_immutability()
RETURNS TRIGGER AS $$
BEGIN
    IF OLD.is_voided = TRUE THEN
        RAISE EXCEPTION 'Voided bills are immutable and cannot be modified or un-voided.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_guard_voided_bill
    BEFORE UPDATE ON bills FOR EACH ROW EXECUTE FUNCTION guard_voided_bill_immutability();

CREATE TABLE expenses (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id      UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    idempotency_key    UUID NOT NULL,
    title              TEXT NOT NULL,
    category           TEXT NOT NULL,
    amount             NUMERIC(12,2) NOT NULL CHECK (amount >= 0),
    payment_mode       TEXT NOT NULL DEFAULT 'cash',
    notes              TEXT NOT NULL DEFAULT '',
    expense_date       TIMESTAMPTZ NOT NULL,
    created_by_user_id TEXT NOT NULL,
    created_by_name    TEXT NOT NULL DEFAULT '',
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (restaurant_id, idempotency_key)
);

CREATE INDEX idx_expenses_tenant_date ON expenses (restaurant_id, expense_date DESC);

CREATE TABLE audit_logs (
    id              UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id   UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    audit_seq       BIGINT NOT NULL,
    timestamp       TIMESTAMPTZ NOT NULL DEFAULT now(),
    category        TEXT NOT NULL,
    severity        TEXT NOT NULL DEFAULT 'info',
    action          TEXT NOT NULL,
    message         TEXT NOT NULL,
    user_id         TEXT NOT NULL DEFAULT 'system',
    user_name       TEXT NOT NULL DEFAULT 'System',
    user_role       TEXT NOT NULL DEFAULT 'system',
    device_id       TEXT NOT NULL DEFAULT 'cloud',
    metadata        JSONB NOT NULL DEFAULT '{}'::jsonb,
    prev_hash       TEXT NOT NULL,
    entry_hash      TEXT NOT NULL,
    UNIQUE (restaurant_id, audit_seq)
);

CREATE INDEX idx_audit_tenant_ts ON audit_logs (restaurant_id, timestamp DESC);

-- Delta sync log for fast mobile reconnects (pruned after 7 days)
CREATE TABLE sync_events (
    event_seq       BIGSERIAL PRIMARY KEY,
    restaurant_id   UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    event_type      TEXT NOT NULL,
    audience        TEXT NOT NULL CHECK (audience IN ('staff', 'kitchen', 'billing', 'all_tenant')),
    payload         JSONB NOT NULL,
    created_at      TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX idx_sync_events_tenant_seq ON sync_events (restaurant_id, event_seq);
```

### 3.2 Mandatory `FORCE ROW LEVEL SECURITY`

```sql
-- Application connects as non-superuser role `plategrid_app`
DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'users', 'paired_devices', 'refresh_tokens', 'menu_categories',
        'menu_items', 'tables', 'table_sessions', 'pending_qr_orders',
        'kots', 'bills', 'expenses', 'audit_logs', 'sync_events'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY;', tbl);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY;', tbl);
        EXECUTE format(
            'CREATE POLICY tenant_iso_%I ON %I USING (restaurant_id = current_setting(''app.restaurant_id'', true)::uuid) WITH CHECK (restaurant_id = current_setting(''app.restaurant_id'', true)::uuid);',
            tbl, tbl
        );
    END LOOP;
END $$;
```

---

## 4. FastAPI Backend Architecture & API Contract

### 4.1 Recommended Service Layout

```text
backend/
├── app/
│   ├── main.py                # FastAPI app, lifespan, CORS, security headers, exception handlers
│   ├── config.py              # Pydantic Settings (DB URL, Redis URL, JWT/HMAC keys, Turnstile)
│   ├── db/
│   │   ├── session.py         # asyncpg pool + `with_tenant(rid)` RLS context manager
│   │   └── migrations/        # Alembic migrations
│   ├── core/
│   │   ├── security.py        # Argon2id, JWT access/refresh, HMAC table sig, AES-GCM PIN cipher
│   │   ├── billing_engine.py  # Exact port of BillCalculator (mixed GST slabs, RBAC discount cap)
│   │   ├── kot_engine.py      # Exact port of KotWorkflow (split-timing item states, post-bill lock)
│   │   ├── audit_chain.py     # SHA-256 hash-chained audit writer + ledger verifier
│   │   └── rate_limit.py      # Redis sliding-window limiter + progressive auth lockout
│   ├── routers/
│   │   ├── auth.py            # /pair, /auth/pin, /auth/login, /auth/refresh, /auth/logout
│   │   ├── public_qr.py       # /public/r/{slug}/t/{code}, /join, /sessions/{id}/orders
│   │   ├── tables.py          # /tables, /open, /rotate-pin, /transfer
│   │   ├── kots.py            # /kots, /items/{idx}/ready, /items/{idx}/serve, /status
│   │   ├── bills.py           # /bills, /void (no hard DELETE)
│   │   ├── menu.py            # /menu/categories, /menu/items, /bulk
│   │   ├── reports.py         # /reports/pnl, /expenses, /backups/archive.json
│   │   ├── sync.py            # /sync/bootstrap, /sync/events?since=, /sync/outbox
│   │   └── admin.py           # Super-admin tenant provisioning & subscription status
│   └── ws/
│       └── hub.py             # Redis Pub/Sub backed tenant + role + guest-session WS rooms
├── web_order/                 # Static hosted Customer Web App (index.html, app.js, styles.css)
├── Dockerfile
└── docker-compose.prod.yml
```

### 4.2 REST API Endpoints

| Group | Method & Path | Auth | Purpose & Key Rules |
| :--- | :--- | :--- | :--- |
| **Pairing** | `POST /api/v1/pair` | Public (Rate-Limited) | Exchange `pairing_code` for `{ restaurant_id, slug, name, staff_directory }`. |
| **Staff Auth** | `POST /api/v1/auth/pin` / `login` | Public (Lockout) | Argon2id check; 5 failures -> 60s -> 5m -> 15m lockout; returns 15m JWT + 7d refresh token. |
| **Staff Auth** | `POST /api/v1/auth/refresh` | Refresh Token | Rotates refresh token; reuse of a used token revokes the entire `family_id`. |
| **Staff Auth** | `POST /api/v1/auth/logout` | Staff Bearer | Revokes `jti` + refresh token; disconnects device WS with close code `4003`. |
| **Sync** | `GET /api/v1/sync/bootstrap` | Staff Bearer | Role-scoped full state snapshot + `latest_event_seq`. |
| **Sync** | `GET /api/v1/sync/events?since=` | Staff Bearer | Ordered delta events since `event_seq`; returns `410` if gap > 7 days (triggers bootstrap). |
| **Outbox** | `POST /api/v1/sync/outbox` | Staff Bearer | Batch FIFO drain of offline Counter PC bills (`OFF-` series), expenses, and settlements via `idempotency_key`. |
| **Tables** | `POST /api/v1/tables/{id}/open` | Staff Bearer | Opens `TableSession`, generates 4-digit PIN, emits `SESSION_OPENED` + `TABLE_UPDATED`. |
| **Tables** | `POST /api/v1/tables/{id}/rotate-pin` | Staff Bearer | Rotates 4-digit PIN; optional `disconnect_existing_guests: true` bumps `token_version`. |
| **Tables** | `POST /api/v1/tables/{id}/transfer` | Staff Bearer | Moves open session + KOTs to a free table; guest cookies stay valid without re-entering PIN. |
| **KOTs** | `POST /api/v1/kots` | Staff (non-Kitchen) | Creates KOT with atomic `KOT-0001` number + `idempotency_key`. |
| **KOTs** | `POST /api/v1/kots/{id}/items/{i}/ready` | Staff Bearer | Toggles item ready; clears parent `ready_at`/`served_at` cleanly on rollback. |
| **KOTs** | `POST /api/v1/kots/{id}/items/{i}/serve` | Staff Bearer | Toggles item served; blocked (`409`) if table session is closed or billed. |
| **Bills** | `POST /api/v1/bills` | Cashier/Mgr/Admin | Single ACID tx: recomputes GST/discounts server-side, allocates `PG-` seq, closes session, nulls PIN, frees table, appends hash-chained audit log. |
| **Bills** | `POST /api/v1/bills/{id}/void` | `canVoidItem` | Marks `is_voided = true` with mandatory `reason`; immutable thereafter. |
| **Public QR** | `GET /api/v1/public/r/{slug}/t/{code}?sig=` | Signed `?sig=` | Returns menu + `table_state` (`free` / `open` / `billing`). Never exposes PINs or staff data. |
| **Public QR** | `POST /api/v1/public/r/{slug}/t/{code}/join` | Signed `?sig=` + PIN | Validates 4-digit PIN; sets `HttpOnly; Secure; SameSite=Lax` guest session cookie. |
| **Public QR** | `POST /api/v1/public/sessions/{id}/orders` | Guest Cookie | Validates `token_version` + `idempotency_key`; dispatches to KDS or `pending_qr_orders`. |
| **Backups** | `GET /api/v1/backups/archive.json` | Admin / Mgr | Downloads complete tenant JSON archive (works even in `suspended` subscription state). |

### 4.3 WebSocket Protocol (`wss://api.<domain>/ws`)
* **Connection:** Staff pass `Authorization: Bearer <jwt>` (or initial `AUTH` frame within 10s) + `since=<event_seq>`. Guests pass their `HttpOnly` cookie on `/ws/public`.
* **Heartbeat:** Client sends `PING` every 20s; server replies `PONG`; stale sockets closed after 60s.
* **Explicit Close Codes:**
  * `4001`: Access token expired -> client silently calls `/auth/refresh` and reconnects.
  * `4003`: Session revoked / staff disabled / device kicked -> client **immediately stops reconnecting** and navigates to Login.
  * `4008`: Auth handshake timeout.
* **Role-Scoped Fanout:** Redis Pub/Sub channel `tenant:{restaurant_id}` publishes events; each gateway worker filters delivery per socket role (`kitchen` never receives `BILL_*`/`EXPENSE_*`/`LOG_*`; `guest` receives only events matching its `session_id`).

---

## 5. Rotating 4-Digit Table PIN & Customer Checkout UX

### 5.1 PIN Generation & Anti-Brute-Force Rules
* **Generation:** CSPRNG (`secrets.randbelow(10000)`) formatted as 4 digits, rejecting weak codes (`0000`, `1111`–`9999`, `1234`, `4321`, `2580`, `0852`) and rejecting `last_pin_hmac` on that table.
* **Layered Rate Limits:**
  1. **Per-IP (Redis + Cloudflare):** Max 5 failed `/join` attempts per IP per 10 minutes.
  2. **Bot Challenge:** After 2 failed attempts from a browser, require an invisible **Cloudflare Turnstile** token.
  3. **Per-Session Distributed Defense:** At **8 total failed attempts** across all IPs on an open session, the server automatically rotates the 4-digit PIN, resets `pin_failed_attempts = 0`, and pushes a `PIN_AUTO_ROTATED` toast to Floor Plan / Waiter POS (*"Unusual PIN tries on T04 — new PIN: 7391"*). Already-joined guests keep their valid cookie uninterrupted.

### 5.2 Guest Checkout Flow (Zero Accidental Orders)
1. **Instant Browse:** Scanning Table T04 opens the menu immediately with zero location popups. Cart is persisted in `localStorage`. If `table_state == 'free'`, checkout displays *"Your cart is saved — ask your server to open Table T04"*, auto-unlocking via WebSocket the moment staff tap **Seat Table**.
2. **4-Digit PIN Unlock (Round 1 Only):** Tapping **Review & Order** without a guest cookie opens a 4-digit keypad sheet. Typing the 4th digit verifies the PIN, sets the `HttpOnly` cookie, and **advances to the Review Sheet**—never auto-submitting.
3. **"Check Your Order" Confirmation Sheet (Every Round):**
   * Lists every dish with Veg/Non-Veg mark, qty, variant, add-ons, cooking note, subtotal, and estimated GST.
   * Includes inline `-` / `+` / remove controls to fix accidental taps in 1 tap.
   * Shows an expandable *"Already ordered on Table T04"* summary so group diners avoid duplicate starters.
   * Explicit notice: *"Please check your items carefully. Once sent to the kitchen, orders cannot be cancelled."*
   * Deliberate final trigger: **Confirm & Send to Kitchen • ₹882** (or slide-to-send on mobile).
4. **7-Second Undo Grace Window:**
   * Shows a 7-second countdown bar (*"Sending to kitchen in 7s…"*) with **Cancel & Edit** and **Send Now**.
   * The `POST /orders` request only fires when the countdown hits `0` (or **Send Now** is tapped), using a stable UUIDv4 `idempotency_key` so retries on patchy 4G never duplicate a KOT.

---

## 6. Counter PC Hybrid Offline Protocol (SQLite WAL + Auto-Print)

### 6.1 Local Encrypted SQLite Schema (`drift` + `sqlcipher_flutter_libs`)
* `local_cache`: Mirrors `config`, `menu_categories`, `menu_items`, `tables`, `sessions`, `kots` with `last_event_seq`.
* `held_bills`: Persists parked walk-in Direct Bill carts to disk so power cuts never lose active carts.
* `offline_counters`: Tracks monotonic local `next_offline_bill_seq` for the `OFF-YYYYMMDD-0001` GST-compliant invoice series.
* `sync_outbox`:
  * Columns: `seq INTEGER PRIMARY KEY AUTOINCREMENT`, `idempotency_key TEXT UNIQUE`, `entity TEXT`, `op TEXT`, `payload_json TEXT`, `status TEXT ('pending'|'syncing'|'synced'|'conflict')`, `retry_count INT`, `last_error TEXT`, `created_at TEXT`.
* `printed_jobs`: Tracks `(entity_type, entity_id)` printed locally so reconnects never double-print a receipt or KOT.

### 6.2 Offline Operational Boundary & Reconciliation
* **Allowed Offline on Counter PC:** Direct Counter / Takeaway billing (`OFF-` series), thermal receipt printing, Held Bills, and settling *already-open* cached dine-in tables.
* **Requires Internet:** Opening *new* dine-in table PIN sessions (waiters on 4G/5G continue normally; Counter PC can tether to a phone hotspot in 10 seconds if needed).
* **FIFO Drain on Reconnect:** Sync worker posts batches of up to 20 outbox items to `POST /api/v1/sync/outbox`. Each item is idempotent on `idempotency_key`. If a cached table received a new cloud KOT while the counter was offline, the server flags the settlement conflict and surfaces a **Reconciliation Banner** on the Counter PC for manager review.
* **Local Auto-Print:** When `paired_devices.is_print_host = true`, incoming WSS `BILL_CREATED` / `KOT_CREATED` events automatically invoke `BillPrinterService` (checked against `printed_jobs` to guarantee at-most-once printing).

---

## 7. Exact PlateGrid Flutter Codebase Migration Map

| Action | Files | Exact Change |
| :--- | :--- | :--- |
| **Delete** | `lib/features/lan_server/lan_host_server_*.dart`, `lan_ip_probe_*.dart` | Remove embedded `shelf` server and LAN interface probing. Remove `shelf`, `shelf_router`, `shelf_web_socket`, `shelf_static`, `network_info_plus` from `pubspec.yaml`. |
| **Delete Cleartext** | `android/app/src/main/res/xml/network_security_config.xml` | Enforce HTTPS / WSS (TLS 1.3) only across all platforms. |
| **Create** | `lib/features/cloud_sync/cloud_sync_service.dart` | Implement `SyncDelegate` (renamed from `LanSyncDelegate`): HTTPS REST client, 15m JWT + auto-refresh, WSS with `since` delta catch-up, stop reconnect on `4001`/`4003`. |
| **Create** | `lib/core/storage/local_sqlite_db.dart` | `drift` + SQLCipher WAL database for Counter PC cache, `sync_outbox`, `held_bills`, `offline_counters`, and `printed_jobs`. |
| **Update Models** | `lib/core/models/restaurant_config.dart`, `table_models.dart`, `bill_models.dart` | Add `restaurantId`, `slug`, `pairingCode`, `highTicketVerifyThreshold`, `hideMenuWhenClosed`; add `tablePin`, `pinVersion`, `pinRotatedAt` on `TableSession`; add `idempotencyKey`, `originMode` on `BillModel`/`KotOrder`. |
| **Update Auth** | `lib/features/accounts/login_screen.dart` | Add one-time **Pair Restaurant** screen/modal before PIN/Password login; store tokens in `flutter_secure_storage`. |
| **Update Floor & Waiter** | `lib/features/tables/widgets/table_order_inspector.dart`, `waiter_orders_screen.dart` | Wire `Seat Table` to `/tables/{id}/open`; display prominent `Table PIN: 4829` pill + **Rotate PIN** action. |
| **Update QR Studio** | `lib/features/tables/qr_studio_screen.dart`, `qr_pdf_service.dart` | Encode `https://order.<domain>/r/<slug>/t/<code>?sig=<hmac>`; remove Wi-Fi password requirement from tents. |
| **Repurpose `/lan`** | `lib/features/lan_server/lan_management_screen.dart` -> `cloud_hub_screen.dart` | Show Cloud Sync latency, Outbox queue status, Paired Devices & Remote Revoke, Counter Auto-Print toggles, and Encrypted Archive Export. Remove 1-second global Riverpod uptime ticker. |
| **Fix Existing Bugs** | `lib/features/billing/bill_form_dialog.dart`, `lib/core/utils/kot_workflow.dart` | Block editing voided bills in UI; clear parent `KotOrder.readyAt`/`servedAt` on item rollback. |

---

## 8. Deployment, Observability & Disaster Recovery Runbook

### 8.1 Production Hosting Stack (Mumbai Region)
* **Launch Tier (1–25 Restaurants, ~₹1,200–₹2,000/mo):**
  * 1x 2 vCPU / 4 GB RAM VPS (Mumbai) running Docker Compose: `fastapi` (2 Uvicorn workers), `postgres:16`, `pgbouncer`, `redis:7`, `caddy` (internal TLS).
  * **Cloudflare** in front of `api.plategrid.in`, `order.plategrid.in`, and `app.plategrid.in` (SSL Strict, WAF, Rate Limiting, Turnstile).
* **Growth Tier (25–150+ Restaurants):** Managed PostgreSQL (Mumbai, HA replica) + 2+ stateless FastAPI containers behind Cloudflare Load Balancing + Managed Redis.

### 8.2 3-2-1 Backup & Recovery
1. **Continuous WAL Archiving (PITR):** Ship PostgreSQL WAL segments every 60 seconds to encrypted **Cloudflare R2 / AWS S3 (Mumbai)** (7-day point-in-time recovery).
2. **Nightly Encrypted Snapshots:** `pg_dump --format=custom` encrypted with `age` / KMS at 04:00 IST daily, retained 30 days.
3. **Owner Self-Service Export:** Always-available `GET /api/v1/backups/archive.json` so restaurant owners can download their complete GST & P&L data anytime.

### 8.3 Observability & Alerts
* Structured JSON logs (`request_id`, `restaurant_id`, `user_id`, `latency_ms`, `status_code`) with sensitive fields (`pin`, `password`, `token`, `sig`) redacted.
* Health probes: `GET /healthz` (process alive) and `GET /readyz` (PostgreSQL + Redis ping).
* Alerts on: 5xx rate > 1%, DB connection pool > 80%, WAL archive failure, or Redis disconnect.

---

## 9. Phased Rollout & Production Verification Gates

| Phase | Deliverables | Mandatory Pass/Fail Gate |
| :--- | :--- | :--- |
| **Phase 1: FastAPI + Postgres Core** | Alembic schema + `FORCE RLS`, Argon2id auth, JWT/refresh rotation, `billing_engine.py`, `kot_engine.py`, hash-chained `audit_logs`, Redis WS hub. | Cross-tenant RLS test (`403`/`404` on foreign IDs), concurrent double-bill test (strictly 1 bill), 8-attempt PIN auto-rotation test. |
| **Phase 2: Hosted Guest Web App + Flutter Cloud Sync** | Deploy `order.<domain>` (browse-first + 4-digit PIN + review + 7s undo), build `CloudSyncService`, remove LAN server & cleartext HTTP, update QR Studio & Floor Plan PIN UI. | End-to-end 4G phone scan -> open table -> PIN -> review -> 7s cancel -> confirm -> KDS chime -> settle -> guest cookie revoked (`401`). |
| **Phase 3: Counter PC SQLite Outbox & Auto-Print** | `drift` + SQLCipher WAL cache, `sync_outbox` FIFO drain, `OFF-` bill series, persisted Held Bills, Counter Auto-Print deduplication, `/cloud` hub screen. | Chaos test: disconnect Counter PC internet -> create 5 `OFF-` bills + 1 held bill -> restart app -> reconnect -> zero duplicates, exact P&L & CA GST CSV match. |
| **Phase 4: Pre-Launch Hardening** | Cloudflare WAF/Turnstile rules, WAL PITR restore drill, load test (200 concurrent WS + 50 req/s), void immutability verification. | Clean isolated DB restore from R2 backup + `audit_logs` hash-chain verification passes 100%. |