# PlateGrid Cloud-First Hybrid — Production Architecture, Database & Rollout Specification

**Version:** 3.0 (Production Master Spec — Ahmedabad Rollout + Free-to-Paid Portability)  
**Architecture:** Cloud-First Multi-Tenant Hybrid (FastAPI + PostgreSQL 16 + Cloudflare Pages + Flutter Counter PC Offline SQLite Outbox)  
**Target Market:** Ahmedabad & Gujarat Restaurants / Cafés (`ap-south-1` Mumbai Backend + Cloudflare `AMD` Edge)  
**Guest Wi-Fi Requirement:** Zero (100% 4G/5G Mobile Data Ready)

---

## 1. Locked Architectural Decisions

| Area | Production Decision |
| :--- | :--- |
| **Cloud Backend (1-B)** | **Python 3.12+ / FastAPI** (async), **SQLAlchemy 2.0 + `asyncpg` + Alembic**, **PostgreSQL 16** (`FORCE ROW LEVEL SECURITY`). Zero vendor SDK lock-in (no Supabase Auth/Realtime/SDK). |
| **Multi-Tenant Staff Auth (2)** | One-time **Terminal Pairing** (`pairing_code` e.g. `PG-AHM-104` or Admin Pairing QR) stored in `flutter_secure_storage`, followed by existing **Quick PIN / Password RBAC** login (Argon2id + 15m JWT + rotating refresh tokens). |
| **Customer QR Ordering Gate (3-A)** | **Instant Browse-First Menu** → **Table-Open Gate** → **Rotating 4-Digit Table PIN** → **Mandatory "Check Your Order" Review Sheet** (with *"Already Ordered on Table Txx"* summary + `Jain`/`Swaminarayan` tags) → **7-Second Undo Grace Window** → **Direct-to-KDS** by default (auto-routed to Waiter Verify if `require_waiter_qr_approval = true` OR order exceeds `high_ticket_verify_threshold`). |
| **Counter PC Offline Mode (4)** | Local encrypted **SQLite (WAL + SQLCipher)** via `drift` on the Counter Windows PC: caches menu/tables/sessions, persists Held Bills, generates GST-compliant `OFF-` bills offline, prints locally via USB/LAN thermal printer, and drains `sync_outbox` FIFO on reconnect. |
| **Customer Web App (5-A)** | Lightweight, zero-dependency **vanilla HTML/CSS/JS** bundle (`< 40 KB` gzipped) hosted on **Cloudflare Pages Free** at `https://order.<domain>/r/<slug>/t/<code>?sig=<hmac>`. |

---

## 2. Zero-Friction Free-to-Paid Infrastructure Plan (Ahmedabad Rollout)

### 2.1 Side-by-Side Stack Map

| Layer | Free Testing Period (`₹0/mo`) | Paid Production (`~₹1,350/mo` Lean or `~₹3,250/mo` Managed DB) | Upgrade Effort |
| :--- | :--- | :--- | :--- |
| **Guest Menu UI (`web_guest/`)** | **Cloudflare Pages Free** (`$0/mo`, Ahmedabad `AMD` edge PoP, 100 custom domains) | **Stays on Cloudflare Pages Free** (`$0/mo`) | **0 minutes** |
| **FastAPI + WebSockets** | **Render Free Web Service** (`$0/mo`, 750 hrs/mo, TLS; sleeps after 15m idle) | **AWS Lightsail Mumbai (`ap-south-1`)** (`$12/mo` 2 vCPU / 2 GB RAM / 60 GB SSD; INR + 18% GST) | **5 minutes** (Docker up + 1 Cloudflare DNS flip) |
| **PostgreSQL 16 Database** | **Supabase Free — Mumbai** (`$0/mo`, 500 MB DB, pauses after 7 days idle, no backups) | **Option A (Lean):** Postgres 16 inside the same Lightsail Mumbai box (`$0` extra) + encrypted R2 backups<br>**Option B (Managed):** **Supabase Pro Mumbai** (`$25/mo`, 8 GB disk, 200 pooled conns, 7-day daily backups) | **10 minutes** (`pg_dump` -> `pg_restore` + 1-line `DATABASE_URL` swap, or 1-click Pro upgrade) |
| **Encrypted Backups** | Manual `pg_dump` on dev machine | **Cloudflare R2** (`$0` up to 10 GB/mo) nightly `age`-encrypted dumps at **4:30 AM IST** + WAL PITR | Automated cron |

### 2.2 The 5 Portability Rules (Zero Code Rewrites on Upgrade)
1. **Custom Domain from Day 1:** Point `order.plategrid.in` -> Cloudflare Pages and `api.plategrid.in` -> Render Free immediately via Cloudflare DNS. Never hardcode `*.onrender.com` or `*.pages.dev` in Flutter builds or printed QR tents. Upgrading to Lightsail Mumbai is a single DNS A-record update.
2. **Plain PostgreSQL Only:** Connect strictly via `DATABASE_URL` (`asyncpg` + SQLAlchemy + Alembic). Never couple to Supabase Auth, Realtime, or PostgREST.
3. **Dual Pooler Mode via `.env`:** `DB_POOLER_MODE=transaction` (for Supabase Transaction Pooler -> sets `statement_cache_size=0`, `pool_pre_ping=True`) vs. `DB_POOLER_MODE=direct` (for Lightsail Docker Postgres / local dev).
4. **Pluggable WebSocket Broker:** Abstract WS fanout behind `PubSubBroker` (`InMemoryBroker` when `REDIS_URL` is unset on Free/Single-VPS; `RedisPubSubBroker` automatically when `REDIS_URL` is set at 25+ restaurants).
5. **Cold-Start UX (Testing Only):** During the Render Free testing period, Flutter and `web_guest/` show a calm *"Connecting to test server…"* retry banner if `/api/v1/health` takes >3 seconds. Move off Render Free before onboarding the first paying restaurant.

### 2.3 Ahmedabad Scaling Tiers (Sized for Sunday 8–11 PM IST & Festival Peaks)

| Stage | Mumbai Server Stack | Approx. Monthly Cost (INR) | Peak Headroom |
| :--- | :--- | :--- | :--- |
| **Stage 0 (Pilot / Test)** | Cloudflare Pages Free + Render Free + Supabase Free Mumbai | **₹0** | Dev & demos only |
| **Stage 1 (1–25 Restaurants)** | Lightsail Mumbai `$12/mo` (2 vCPU / 2 GB RAM) All-in-One Docker + Cloudflare R2 Free | **~₹1,350/mo** (incl. GST) | 150–300 staff terminals + 1,000+ guest browsers |
| **Stage 2 (25–100 Restaurants)** | Lightsail Mumbai `$24/mo` (4 GB RAM) FastAPI + Redis + Managed PostgreSQL Mumbai (`$30/mo`) | **~₹5,800 – ₹6,500/mo** | 600–1,000 staff WS + 5,000+ Sunday-night guests |
| **Stage 3 (100–300+ Restaurants)** | 2x FastAPI/WS instances behind Cloudflare + Managed HA Postgres Mumbai + Redis + R2 PITR | **~₹16,000 – ₹22,000/mo** | Zero-downtime deploys & automatic DB failover |

---

## 3. Production System Topology

```mermaid
flowchart TB
    subgraph Edge["Cloudflare Edge (Ahmedabad AMD PoP)"]
        WAF["TLS 1.3 + HSTS + WAF + DDoS<br/>Family-Hotspot-Safe GET Limits + Strict PIN/Order Limits"]
        PAGES["Cloudflare Pages (Free)<br/>order.plategrid.in (Vanilla Guest Menu)"]
    end

    subgraph Clients["4G / 5G & Broadband Terminals"]
        Guest["Guest Phone Browser<br/>https://order.plategrid.in/r/slug/t/T04?sig=..."]
        Waiter["Waiter Phone / Tablet<br/>Flutter App (Mobile Data)"]
        KDS["Kitchen Display (KDS)<br/>Tablet / Monitor"]
        Owner["Owner Mobile / Web<br/>Live P&L Anywhere"]
    end

    subgraph Cloud["Mumbai Region (ap-south-1)"]
        API["FastAPI + Uvicorn<br/>REST API + Tenant/Role-Scoped WSS Hub"]
        PG[("PostgreSQL 16 (ACID + FORCE RLS)<br/>plategrid_app NOBYPASSRLS Role")]
        R2[("Cloudflare R2<br/>4:30 AM IST Encrypted Dumps + WAL PITR")]
    end

    subgraph Counter["Counter Windows PC (Hybrid Offline-Safe)"]
        POS["Flutter POS App"]
        SQL[("SQLite WAL + SQLCipher<br/>Menu/Table Cache + sync_outbox + Held Bills")]
        PRN["USB / LAN Thermal Printer<br/>58mm / 80mm Auto-Print"]
        POS <--> SQL
        POS --> PRN
    end

    Guest --> WAF --> PAGES
    Guest & Waiter & KDS & Owner --> WAF --> API
    POS <-->|"HTTPS / WSS + FIFO Outbox Drain"| WAF
    API <--> PG
    PG --> R2
```

---

## 4. Production Multi-Tenant PostgreSQL 16 Database Design

### 4.1 Role Separation (Mandatory for True RLS Enforcement)
* **`plategrid_migrator`:** Owns tables and runs Alembic migrations.
* **`plategrid_app` (`NOSUPERUSER NOBYPASSRLS`):** Runtime role used by FastAPI. Every tenant request opens a transaction and runs `SELECT set_config('app.restaurant_id', :rid, true);` derived strictly from the verified JWT—making cross-tenant data leaks impossible at the database engine level.

### 4.2 Complete Schema DDL

```sql
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- ============================================================================
-- 1. TENANTS, SUBSCRIPTION GATE & ATOMIC COUNTERS
-- ============================================================================
CREATE TABLE restaurants (
    id                           UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    slug                         TEXT NOT NULL UNIQUE,               -- URL key: /r/bistro-sbr/t/T04
    pairing_code                 TEXT NOT NULL UNIQUE,               -- One-time terminal pairing code e.g. PG-AHM-104
    name                         TEXT NOT NULL,
    address                      TEXT NOT NULL DEFAULT '',
    phone                        TEXT NOT NULL DEFAULT '',
    gstin                        TEXT NOT NULL DEFAULT '',           -- 15-char Indian GSTIN
    state_code                   CHAR(2) NOT NULL DEFAULT '24',      -- 24 = Gujarat
    gst_enabled_by_default       BOOLEAN NOT NULL DEFAULT TRUE,
    default_gst_percent          NUMERIC(5,2) NOT NULL DEFAULT 5.00,
    currency_symbol              TEXT NOT NULL DEFAULT '₹',
    bill_footer_note             TEXT NOT NULL DEFAULT 'Thank you for dining with us!',
    printer_paper_size           TEXT NOT NULL DEFAULT '80mm' CHECK (printer_paper_size IN ('58mm','80mm','a4')),

    -- Public QR & Ordering Security Policy
    enable_customer_self_order   BOOLEAN NOT NULL DEFAULT TRUE,
    hide_menu_when_table_closed  BOOLEAN NOT NULL DEFAULT FALSE,
    require_waiter_qr_approval   BOOLEAN NOT NULL DEFAULT FALSE,     -- FALSE by default (4-digit PIN proves table presence)
    high_ticket_verify_threshold NUMERIC(10,2) NOT NULL DEFAULT 3000.00,
    require_signed_qr_urls       BOOLEAN NOT NULL DEFAULT TRUE,
    qr_signing_secret            TEXT NOT NULL,                      -- 256-bit base64url HMAC secret (NEVER exposed)
    qr_key_version               INT NOT NULL DEFAULT 1,
    qr_studio_prefs              JSONB NOT NULL DEFAULT '{}'::jsonb,

    -- SaaS Subscription Gate (Suspended = reads & CA exports ALWAYS allowed; new writes blocked)
    plan_tier                    TEXT NOT NULL DEFAULT 'trial' CHECK (plan_tier IN ('trial','starter','pro','enterprise')),
    subscription_status          TEXT NOT NULL DEFAULT 'active' CHECK (subscription_status IN ('active','grace','suspended')),
    subscription_expires_at      TIMESTAMPTZ,
    grace_until                  TIMESTAMPTZ,

    created_at                   TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at                   TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Row-locked via SELECT ... FOR UPDATE for gap-free GST invoice & KOT sequences
CREATE TABLE restaurant_counters (
    restaurant_id                UUID PRIMARY KEY REFERENCES restaurants(id) ON DELETE CASCADE,
    fiscal_year_code             TEXT NOT NULL DEFAULT '2627',       -- e.g. FY 2026-27
    next_kot_seq                 BIGINT NOT NULL DEFAULT 1,
    next_bill_seq                BIGINT NOT NULL DEFAULT 1,          -- Cloud series: PG-2627-0001
    next_offline_bill_seq        BIGINT NOT NULL DEFAULT 1,          -- Counter PC fallback: OFF-2627-0001
    next_audit_seq               BIGINT NOT NULL DEFAULT 1,          -- Monotonic hash-chain index
    next_sync_seq                BIGINT NOT NULL DEFAULT 1           -- Monotonic delta-sync cursor
);

-- ============================================================================
-- 2. STAFF ACCOUNTS, RBAC, PAIRED TERMINALS & TOKEN REVOCATION
-- ============================================================================
CREATE TABLE users (
    id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id        UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    username             TEXT NOT NULL,
    display_name         TEXT NOT NULL,
    role                 TEXT NOT NULL CHECK (role IN ('admin','manager','cashier','waiter','kitchen')),
    password_hash        TEXT NOT NULL,                              -- Argon2id
    pin_hash             TEXT NOT NULL,                              -- Argon2id
    permissions          JSONB NOT NULL DEFAULT '{}'::jsonb,
    is_active            BOOLEAN NOT NULL DEFAULT TRUE,
    failed_auth_count    INT NOT NULL DEFAULT 0,
    locked_until         TIMESTAMPTZ,
    token_revoked_before TIMESTAMPTZ,
    created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (restaurant_id, username)
);

CREATE TABLE terminals (
    id                   UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id        UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    device_id            TEXT NOT NULL,
    device_name          TEXT NOT NULL,
    terminal_type        TEXT NOT NULL CHECK (terminal_type IN ('counter_pc','waiter_mobile','kds_tablet','admin_web')),
    pairing_secret_hash  TEXT NOT NULL,
    auto_print_kot       BOOLEAN NOT NULL DEFAULT FALSE,
    auto_print_bill      BOOLEAN NOT NULL DEFAULT FALSE,
    last_seen_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    revoked_at           TIMESTAMPTZ,
    created_at           TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (restaurant_id, device_id)
);

CREATE TABLE refresh_tokens (
    jti                  UUID PRIMARY KEY,
    family_id            UUID NOT NULL,                              -- Reuse detection revokes entire family
    restaurant_id        UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    user_id              UUID NOT NULL REFERENCES users(id) ON DELETE CASCADE,
    terminal_id          UUID REFERENCES terminals(id) ON DELETE SET NULL,
    token_hash           TEXT NOT NULL UNIQUE,                       -- SHA-256(raw_refresh_token)
    issued_ip            INET,
    expires_at           TIMESTAMPTZ NOT NULL,
    used_at              TIMESTAMPTZ,
    revoked_at           TIMESTAMPTZ
);

-- ============================================================================
-- 3. MENU CATALOG
-- ============================================================================
CREATE TABLE menu_categories (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id  UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    name           TEXT NOT NULL,
    sort_order     INT NOT NULL DEFAULT 0,
    is_active      BOOLEAN NOT NULL DEFAULT TRUE,
    updated_at     TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE menu_items (
    id                UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id     UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    category_id       UUID NOT NULL REFERENCES menu_categories(id) ON DELETE RESTRICT,
    name              TEXT NOT NULL,
    description       TEXT NOT NULL DEFAULT '',
    price             NUMERIC(10,2) NOT NULL CHECK (price >= 0),
    gst_percent       NUMERIC(5,2) NOT NULL DEFAULT 5.00 CHECK (gst_percent >= 0 AND gst_percent <= 100),
    dietary_type      TEXT NOT NULL DEFAULT 'veg' CHECK (dietary_type IN ('veg','nonVeg','egg')),
    variants          JSONB NOT NULL DEFAULT '[]'::jsonb,
    add_ons           JSONB NOT NULL DEFAULT '[]'::jsonb,
    is_available      BOOLEAN NOT NULL DEFAULT TRUE,
    is_best_seller    BOOLEAN NOT NULL DEFAULT FALSE,
    sku               TEXT NOT NULL DEFAULT '',
    prep_time_minutes INT NOT NULL DEFAULT 12 CHECK (prep_time_minutes BETWEEN 1 AND 300),
    sort_order        INT NOT NULL DEFAULT 0,
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- ============================================================================
-- 4. FLOOR PLAN TABLES & ROTATING 4-DIGIT PIN SESSIONS
-- ============================================================================
CREATE TABLE dining_tables (
    id                  UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id       UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    code                TEXT NOT NULL,
    name                TEXT NOT NULL,
    zone                TEXT NOT NULL DEFAULT 'Main Hall',
    capacity            INT NOT NULL DEFAULT 4 CHECK (capacity BETWEEN 1 AND 64),
    status              TEXT NOT NULL DEFAULT 'free' CHECK (status IN ('free','draftCart','activeSession','billPrinted')),
    current_session_id  UUID,
    shape               TEXT CHECK (shape IN ('rectangle','round','diamond','booth','bar')),
    layout_x            DOUBLE PRECISION,
    layout_y            DOUBLE PRECISION,
    layout_rotation_deg DOUBLE PRECISION NOT NULL DEFAULT 0.0,
    qr_headline         TEXT NOT NULL DEFAULT 'Scan to Order',
    qr_accent_color_hex TEXT NOT NULL DEFAULT '#0071E3',
    updated_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (restaurant_id, code)
);

CREATE TABLE table_sessions (
    session_id          UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id       UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    table_id            UUID NOT NULL REFERENCES dining_tables(id) ON DELETE RESTRICT,
    table_code          TEXT NOT NULL,
    status              TEXT NOT NULL DEFAULT 'open' CHECK (status IN ('open','draftQr','waiterVerified','billing','closed')),
    guest_count         INT NOT NULL DEFAULT 2 CHECK (guest_count BETWEEN 1 AND 64),
    customer_note       TEXT NOT NULL DEFAULT '',

    -- Rotating 4-Digit Table PIN & Brute-Force Protection
    table_pin_hash      TEXT,                                        -- HMAC-SHA256(pepper, rid:session_id:pin)
    table_pin_enc       TEXT,                                        -- AES-GCM encrypted for active staff UI; NULL on close
    previous_pin_hash   TEXT,                                        -- Prevents consecutive reuse on same table
    pin_version         INT NOT NULL DEFAULT 1,
    pin_failed_attempts INT NOT NULL DEFAULT 0,                      -- Auto-rotates at 8 across all IPs
    pin_rotated_at      TIMESTAMPTZ NOT NULL DEFAULT now(),
    token_version       INT NOT NULL DEFAULT 1,                      -- Bump to instantly revoke all guest cookies

    draft_items         JSONB NOT NULL DEFAULT '[]'::jsonb,
    opened_by_user_id   UUID REFERENCES users(id) ON DELETE SET NULL,
    verified_by_user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    verified_by_name    TEXT,
    created_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    verified_at         TIMESTAMPTZ,
    closed_at           TIMESTAMPTZ
);

-- HARD INVARIANT: At most ONE non-closed session per table
CREATE UNIQUE INDEX uq_one_open_session_per_table
    ON table_sessions (restaurant_id, table_id)
    WHERE status <> 'closed';

-- ============================================================================
-- 5. KOTS & LINE ITEMS (JAIN / SWAMINARAYAN PREP TAGS & SPLIT TIMING)
-- ============================================================================
CREATE TABLE kots (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id      UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    kot_number         TEXT NOT NULL,
    idempotency_key    UUID NOT NULL,
    session_id         UUID REFERENCES table_sessions(session_id) ON DELETE RESTRICT,
    table_id           UUID REFERENCES dining_tables(id) ON DELETE SET NULL,
    table_code         TEXT,
    source             TEXT NOT NULL CHECK (source IN ('table','customerSelfOrder','takeawayDirectBill')),
    status             TEXT NOT NULL DEFAULT 'newOrder' CHECK (status IN ('newOrder','preparing','ready','served','voided')),
    notes              TEXT NOT NULL DEFAULT '',
    created_by_user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    created_by_name    TEXT NOT NULL,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    prepared_at        TIMESTAMPTZ,
    ready_at           TIMESTAMPTZ,
    served_at          TIMESTAMPTZ,
    UNIQUE (restaurant_id, idempotency_key),
    UNIQUE (restaurant_id, kot_number)
);

CREATE TABLE kot_items (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    kot_id        UUID NOT NULL REFERENCES kots(id) ON DELETE CASCADE,
    item_index    INT NOT NULL,
    menu_item_id  UUID REFERENCES menu_items(id) ON DELETE SET NULL,
    name          TEXT NOT NULL,
    variant_name  TEXT,
    add_ons       JSONB NOT NULL DEFAULT '[]'::jsonb,
    prep_tags     TEXT[] NOT NULL DEFAULT '{}',                      -- {'Jain','Swaminarayan','No Onion/Garlic','Less Spicy'}
    dietary_type  TEXT NOT NULL DEFAULT 'veg',
    qty           INT NOT NULL CHECK (qty BETWEEN 1 AND 999),
    unit_price    NUMERIC(10,2) NOT NULL CHECK (unit_price >= 0),
    gst_percent   NUMERIC(5,2) NOT NULL DEFAULT 5.00,
    notes         TEXT NOT NULL DEFAULT '',
    is_done       BOOLEAN NOT NULL DEFAULT FALSE,
    ready_at      TIMESTAMPTZ,
    is_served     BOOLEAN NOT NULL DEFAULT FALSE,
    served_at     TIMESTAMPTZ,
    is_voided     BOOLEAN NOT NULL DEFAULT FALSE,
    void_reason   TEXT NOT NULL DEFAULT '',
    UNIQUE (kot_id, item_index)
);

-- ============================================================================
-- 6. GST BILLS (SERVER-AUTHORITATIVE, ZERO DOUBLE-BILL, VOID IMMUTABILITY)
-- ============================================================================
CREATE TABLE bills (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id      UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    bill_number        TEXT NOT NULL,                                -- PG-2627-0001 or OFF-2627-0001
    invoice_series     TEXT NOT NULL DEFAULT 'PG' CHECK (invoice_series IN ('PG','OFF')),
    idempotency_key    UUID NOT NULL,
    order_type         TEXT NOT NULL CHECK (order_type IN ('table','directCounter','takeaway')),
    session_id         UUID REFERENCES table_sessions(session_id) ON DELETE RESTRICT,
    table_id           UUID REFERENCES dining_tables(id) ON DELETE SET NULL,
    table_code         TEXT,
    subtotal           NUMERIC(12,2) NOT NULL CHECK (subtotal >= 0),
    gst_enabled        BOOLEAN NOT NULL DEFAULT TRUE,
    cgst_amount        NUMERIC(12,2) NOT NULL DEFAULT 0,
    sgst_amount        NUMERIC(12,2) NOT NULL DEFAULT 0,
    total_tax          NUMERIC(12,2) NOT NULL DEFAULT 0,
    discount_type      TEXT NOT NULL DEFAULT 'none' CHECK (discount_type IN ('none','flatInr','percent')),
    discount_value     NUMERIC(10,2) NOT NULL DEFAULT 0,
    discount_amount    NUMERIC(12,2) NOT NULL DEFAULT 0,
    grand_total        NUMERIC(12,2) NOT NULL CHECK (grand_total >= 0),
    payment_mode       TEXT NOT NULL CHECK (payment_mode IN ('cash','upi','card','split')),
    payment_breakdown  JSONB NOT NULL DEFAULT '{}'::jsonb,
    cash_received      NUMERIC(12,2) NOT NULL DEFAULT 0,
    change_due         NUMERIC(12,2) NOT NULL DEFAULT 0,
    customer_name      TEXT NOT NULL DEFAULT '',
    customer_phone     TEXT NOT NULL DEFAULT '',
    notes              TEXT NOT NULL DEFAULT '',
    created_by_user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    created_by_name    TEXT NOT NULL,
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),           -- Preserves client timestamp for OFF- bills
    synced_at          TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_voided          BOOLEAN NOT NULL DEFAULT FALSE,
    void_reason        TEXT NOT NULL DEFAULT '',
    voided_by_user_id  UUID REFERENCES users(id) ON DELETE SET NULL,
    voided_at          TIMESTAMPTZ,
    UNIQUE (restaurant_id, idempotency_key),
    UNIQUE (restaurant_id, bill_number)
);

-- HARD INVARIANT: Zero double-billing on any table session
CREATE UNIQUE INDEX uq_active_session_bill
    ON bills (restaurant_id, session_id)
    WHERE session_id IS NOT NULL AND is_voided = FALSE;

CREATE TABLE bill_items (
    id            UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    bill_id       UUID NOT NULL REFERENCES bills(id) ON DELETE RESTRICT,
    menu_item_id  UUID REFERENCES menu_items(id) ON DELETE SET NULL,
    name          TEXT NOT NULL,
    variant_name  TEXT,
    add_ons       JSONB NOT NULL DEFAULT '[]'::jsonb,
    prep_tags     TEXT[] NOT NULL DEFAULT '{}',
    dietary_type  TEXT NOT NULL DEFAULT 'veg',
    qty           INT NOT NULL CHECK (qty > 0),
    unit_price    NUMERIC(10,2) NOT NULL CHECK (unit_price >= 0),
    gst_percent   NUMERIC(5,2) NOT NULL DEFAULT 5.00,
    line_subtotal NUMERIC(12,2) NOT NULL,
    line_tax      NUMERIC(12,2) NOT NULL
);

CREATE OR REPLACE FUNCTION enforce_bill_immutability() RETURNS TRIGGER AS $$
BEGIN
    IF TG_OP = 'DELETE' THEN
        RAISE EXCEPTION 'Hard DELETE on bills is forbidden; use audited VOID instead.';
    END IF;
    IF OLD.is_voided = TRUE THEN
        RAISE EXCEPTION 'Voided bill % is permanently immutable.', OLD.bill_number;
    END IF;
    IF NEW.is_voided = TRUE AND length(trim(NEW.void_reason)) < 3 THEN
        RAISE EXCEPTION 'Voiding a bill requires a non-empty audit reason.';
    END IF;
    RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_bills_immutable
    BEFORE UPDATE OR DELETE ON bills
    FOR EACH ROW EXECUTE FUNCTION enforce_bill_immutability();

-- ============================================================================
-- 7. EXPENSES, APPEND-ONLY HASH-CHAINED AUDIT LOGS & DELTA SYNC CURSOR
-- ============================================================================
CREATE TABLE expenses (
    id                 UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id      UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    idempotency_key    UUID NOT NULL,
    title              TEXT NOT NULL,
    category           TEXT NOT NULL DEFAULT 'General',
    amount             NUMERIC(12,2) NOT NULL CHECK (amount > 0),
    payment_mode       TEXT NOT NULL DEFAULT 'cash' CHECK (payment_mode IN ('cash','upi','card','split')),
    notes              TEXT NOT NULL DEFAULT '',
    expense_date       DATE NOT NULL,
    created_by_user_id UUID REFERENCES users(id) ON DELETE SET NULL,
    created_by_name    TEXT NOT NULL DEFAULT '',
    created_at         TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (restaurant_id, idempotency_key)
);

CREATE TABLE audit_logs (
    id             UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    restaurant_id  UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    seq_no         BIGINT NOT NULL,
    timestamp      TIMESTAMPTZ NOT NULL DEFAULT now(),
    category       TEXT NOT NULL,
    severity       TEXT NOT NULL DEFAULT 'info' CHECK (severity IN ('info','warning','critical')),
    action         TEXT NOT NULL,
    message        TEXT NOT NULL,
    user_id        TEXT NOT NULL DEFAULT 'system',
    user_name      TEXT NOT NULL DEFAULT 'System',
    user_role      TEXT NOT NULL DEFAULT 'system',
    device_id      TEXT NOT NULL DEFAULT 'cloud',
    metadata       JSONB NOT NULL DEFAULT '{}'::jsonb,               -- Always pre-redacted
    prev_hash      CHAR(64) NOT NULL,                                -- '0'*64 for seq_no = 1
    entry_hash     CHAR(64) NOT NULL,                                -- SHA-256(prev_hash|rid|seq|ts|actor|action|msg|meta)
    UNIQUE (restaurant_id, seq_no)
);

CREATE OR REPLACE FUNCTION enforce_audit_append_only() RETURNS TRIGGER AS $$
BEGIN
    RAISE EXCEPTION 'audit_logs is strictly append-only (UPDATE/DELETE forbidden).';
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER trg_audit_logs_append_only
    BEFORE UPDATE OR DELETE ON audit_logs
    FOR EACH ROW EXECUTE FUNCTION enforce_audit_append_only();

CREATE TABLE sync_events (
    restaurant_id  UUID NOT NULL REFERENCES restaurants(id) ON DELETE CASCADE,
    event_seq      BIGINT NOT NULL,
    event_type     TEXT NOT NULL,
    min_role_scope TEXT NOT NULL DEFAULT 'all',                      -- 'all','floor','billing','admin'
    payload        JSONB NOT NULL,
    created_at     TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (restaurant_id, event_seq)
);

-- ============================================================================
-- 8. PERFORMANCE INDEXES & FORCE ROW LEVEL SECURITY
-- ============================================================================
CREATE INDEX idx_bills_tenant_date        ON bills (restaurant_id, created_at DESC);
CREATE INDEX idx_bills_tenant_active      ON bills (restaurant_id, created_at DESC) WHERE is_voided = FALSE;
CREATE INDEX idx_kots_tenant_active       ON kots (restaurant_id, created_at ASC) WHERE status IN ('newOrder','preparing','ready');
CREATE INDEX idx_kots_session             ON kots (restaurant_id, session_id);
CREATE INDEX idx_sessions_tenant_open     ON table_sessions (restaurant_id, table_id) WHERE status <> 'closed';
CREATE INDEX idx_expenses_tenant_date     ON expenses (restaurant_id, expense_date DESC);
CREATE INDEX idx_audit_tenant_ts          ON audit_logs (restaurant_id, timestamp DESC);
CREATE INDEX idx_menu_items_tenant_cat    ON menu_items (restaurant_id, category_id, sort_order);

DO $$
DECLARE
    tbl TEXT;
BEGIN
    FOREACH tbl IN ARRAY ARRAY[
        'restaurant_counters','users','terminals','refresh_tokens',
        'menu_categories','menu_items','dining_tables','table_sessions',
        'kots','kot_items','bills','bill_items','expenses','audit_logs','sync_events'
    ] LOOP
        EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY;', tbl);
        EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY;', tbl);
        EXECUTE format(
            'CREATE POLICY tenant_isolation_%I ON %I USING (restaurant_id = nullif(current_setting(''app.restaurant_id'', true), '''')::uuid) WITH CHECK (restaurant_id = nullif(current_setting(''app.restaurant_id'', true), '''')::uuid);',
            tbl, tbl
        );
    END LOOP;
END $$;
```

---

## 5. REST API, WebSocket & Guest Checkout Contract

### 5.1 Core Endpoints
* **Pairing & Staff Auth:** `POST /api/v1/terminals/pair`, `POST /api/v1/auth/pin`, `POST /api/v1/auth/login`, `POST /api/v1/auth/refresh` (rotating family with reuse revocation), `POST /api/v1/auth/logout`.
* **Sync & Outbox:** `GET /api/v1/sync/bootstrap` (role-scoped), `GET /api/v1/sync/delta?since_seq=`, `POST /api/v1/sync/outbox` (idempotent FIFO drain of Counter PC `OFF-` bills & expenses).
* **Tables & PINs:** `POST /api/v1/tables/{id}/open`, `POST /api/v1/tables/{id}/rotate-pin` (optional `disconnect_existing_guests: true`), `POST /api/v1/tables/{id}/transfer`.
* **KOTs & Bills:** `POST /api/v1/kots`, `POST /api/v1/kots/{id}/items/{i}/ready`, `POST /api/v1/kots/{id}/items/{i}/serve`, `POST /api/v1/bills` (server-authoritative GST/discounts + single ACID settlement), `POST /api/v1/bills/{id}/void` (hard `DELETE` disabled).
* **Public Guest QR:** `GET /api/v1/public/r/{slug}/t/{code}?sig=` (`120 req/min/IP` for family hotspots), `POST /api/v1/public/r/{slug}/t/{code}/join` (`5` fails / 10m / IP + Turnstile + **auto-rotate PIN at `8` cross-IP fails**), `POST /api/v1/public/sessions/{id}/orders`.
* **Backups:** `GET /api/v1/backups/archive.json` (always accessible even if `subscription_status == 'suspended'`).

### 5.2 Guest Checkout UX (Zero Accidental Orders)
1. **Instant Browse:** Menu loads immediately over 4G/5G with zero Wi-Fi/GPS popups; cart saved in `localStorage`.
2. **4-Digit PIN Unlock (Round 1 Only):** Entering the 4th digit validates the PIN, sets the first-party `HttpOnly; Secure; SameSite=Lax` cookie (`Domain=.plategrid.in`), and **advances to the Review Sheet**—never auto-submitting.
3. **"Check Your Order" Review Modal (Every Round):**
   * Expandable **"Already Ordered on Table Txx"** group-dining summary.
   * Inline `-` / `+` / remove controls + 1-tap `Jain`, `Swaminarayan`, `No Onion/Garlic`, `Less Spicy` prep tags.
   * Clear warning: *"Please check your items carefully. Once sent to the kitchen, orders cannot be cancelled."*
4. **7-Second Undo Grace Window:** Full-width countdown bar (*"Sending to kitchen in 7s…"*) with **Cancel & Edit** and **Send Now**; fires `POST /orders` with a UUID `idempotency_key` only when timer reaches `0`.
5. **Instant Settlement Revocation:** Bill settlement closes the session, nulls the PIN, increments `token_version`, and pushes `SESSION_CLOSED` over WSS.

### 5.3 WebSocket Close Codes
* `4001`: Access JWT expired -> client silently calls `/auth/refresh` and reconnects.
* `4003`: Session revoked / staff disabled / device kicked -> client **immediately stops reconnecting** and navigates to Login.
* `FULL_RELOAD` frames carry an empty payload so each client pulls its own role-scoped bootstrap (kitchen/waiter devices never receive financial bills, expenses, or audit logs).

---

## 6. Counter PC Hybrid Offline Protocol & Flutter Migration Map

### 6.1 Local Encrypted SQLite (`drift` + `sqlcipher_flutter_libs`, WAL Mode)
* Mirrors `config`, `menu_categories`, `menu_items`, `dining_tables`, `table_sessions`, `kots` + `last_event_seq`.
* Persists `heldDirectBillsProvider` to disk so power flickers never drop parked walk-in carts.
* Tracks monotonic `next_offline_bill_seq` (`OFF-2627-0001`), FIFO `sync_outbox` (`idempotency_key`), and `printed_jobs` (at-most-once local Counter Auto-Print deduplication via `BillPrinterService`).

### 6.2 Flutter Codebase Changes (Desktop `>= 1024px` Layouts Preserved)
* **Retire:** `lib/features/lan_server/lan_host_server_*.dart`, `lan_ip_probe_*.dart`, and Android `cleartextTrafficPermitted="true"`.
* **Add:** `CloudSyncService` (implementing `SyncDelegate`), `LocalSqliteDb`, one-time Terminal Pairing on `LoginScreen`, `Table PIN: 4829` + **Rotate PIN** in `TableOrderInspector` & `WaiterOrdersScreen`, `prepTags` (`Jain`/`Swaminarayan`) in `OrderLineItem` / `WaiterKotCartPanel` / `KdsTicketCard`, and `/cloud` Hub screen.
* **Fix Existing Bugs:** Block editing voided bills in `BillFormDialog`, clear parent `KotOrder.readyAt`/`servedAt` on item rollback in `KotWorkflow`, reset 15m idle auto-lock on keyboard events (`lib/app.dart`), and remove the global 1-second Riverpod uptime ticker.

---

## 7. Ahmedabad Operations, 4:30 AM IST Backups & Free-to-Paid Cutover

* **Maintenance Window:** Schedule all automated `pg_dump` backups, `age` encryption, Cloudflare R2 uploads (30-day retention), and WAL cleanup strictly at **4:30 AM IST (`23:00 UTC`)**—never at midnight, since Ahmedabad late-night cafés bill until 1:30–2:30 AM.
* **15-Minute Free-to-Paid Cutover:**
  1. Boot `infra/docker-compose.prod.yml` on AWS Lightsail Mumbai (`$12/mo`).
  2. Run `infra/scripts/migrate_free_to_paid.sh` at 4:30 AM IST (`pg_dump` from Supabase Free -> `pg_restore` into Lightsail Postgres -> verify row counts & `audit_logs` hash chain).
  3. Update `api.plategrid.in` DNS record in Cloudflare to Lightsail Mumbai's static IP.
  4. Zero code changes, zero broken QR codes, zero data loss.