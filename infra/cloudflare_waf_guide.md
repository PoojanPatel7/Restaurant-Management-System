# PlateGrid Cloud — Cloudflare WAF, Rate-Limiting & Origin Hardening Guide

This runbook documents the production Cloudflare edge configuration sitting in front of `api.<domain>`, `order.<domain>`, and `app.<domain>`. App-level guards in FastAPI and PostgreSQL remain active regardless of Cloudflare so defense-in-depth holds even if traffic hits Caddy directly.

---

## 1. DNS & Proxy Mode

| Subdomain | Record | Proxy Status | Origin Target |
| :--- | :--- | :--- | :--- |
| `api.<domain>` | `A` / `AAAA` | Proxied (Orange Cloud) | VPS Public IP (Caddy `:443`) |
| `order.<domain>` | `A` / `AAAA` | Proxied (Orange Cloud) | VPS Public IP (Caddy `:443`) |
| `app.<domain>` | `CNAME` | Proxied (Orange Cloud) | Cloudflare Pages / Edge Static Host |

- Never expose ports `5432` (PostgreSQL), `6379` (Redis), or `8000` (Uvicorn) on the VPS firewall (`ufw` / cloud security group). Allow only SSH (VPN/allowlisted IP) plus TCP `80`/`443` from Cloudflare IPv4/IPv6 ranges.

---

## 2. SSL/TLS & Transport Hardening

1. **SSL/TLS Encryption Mode:** **Full (strict)** with a Cloudflare Origin Certificate (15-year ECDSA) or ACME cert on Caddy.
2. **Minimum TLS Version:** **TLS 1.2** (enable **TLS 1.3** + **0-RTT Disabled** to avoid replay of non-idempotent POST requests).
3. **Always Use HTTPS:** Enabled.
4. **HSTS:** Enabled (`max-age=63072000; includeSubDomains; preload`) — matches `infra/Caddyfile`.
5. **Authenticated Origin Pulls (mTLS):** Enable Cloudflare Zone Origin Pulls so Caddy rejects direct IP scans bypassing Cloudflare.

---

## 3. Cloudflare Rate Limiting Rules (Aligned With Backend)

Configure under **Security -> WAF -> Rate limiting rules**:

| Rule Name | Expression (`http.request.uri.path`) | Characteristics | Threshold | Action | Duration |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **RL-01: Guest Table PIN Join** | `(starts_with(http.request.uri.path, "/api/v1/public/r/") or starts_with(http.request.uri.path, "/api/v1/public/tables/")) and ends_with(http.request.uri.path, "/join")` | `ip.src` | **5 requests / 10 min** (failed 401/403/429 responses) or **15 req / 10 min** total | Block (`429`) | 10 min |
| **RL-02: Guest Order Submit** | `starts_with(http.request.uri.path, "/api/v1/public/sessions/") and ends_with(http.request.uri.path, "/orders")` | `ip.src` | **15 requests / 1 min** | Block (`429`) | 2 min |
| **RL-03: Auth, Pairing & Self-Serve Signup** | `http.request.uri.path in {"/api/v1/pair" "/api/v1/auth/pin" "/api/v1/auth/login" "/api/v1/auth/owner-login" "/api/v1/auth/refresh" "/api/v1/public/register"}` | `ip.src` | **10 requests / 5 min** | Block (`429`) | 5 min |
| **RL-04: Counter Outbox & API Write Burst** | `starts_with(http.request.uri.path, "/api/v1/") and http.request.method in {"POST" "PUT" "DELETE"}` | `ip.src` | **120 requests / 1 min** | Block (`429`) | 1 min |
| **RL-05: WebSocket Connection Churn** | `http.request.uri.path in {"/ws" "/ws/public"}` | `ip.src` | **20 upgrades / 1 min** | Block (`429`) | 1 min |

> Note: FastAPI additionally enforces its own per-IP (5 failed `/join` tries / 10 min) and cross-IP session-wide (8 failed `/join` tries -> auto-rotate table PIN + WSS alert) caps in `app/core/rate_limit.py`.

---

## 4. Custom WAF Firewall Rules

Configure under **Security -> WAF -> Custom rules**:

1. **WAF-01: Block Non-Standard HTTP Methods**
   - Expression: `(not http.request.method in {"GET" "POST" "PUT" "PATCH" "DELETE" "OPTIONS" "HEAD"})`
   - Action: **Block**
2. **WAF-02: Enforce JSON Content-Type on API Mutations**
   - Expression: `(starts_with(http.request.uri.path, "/api/v1/") and http.request.method in {"POST" "PUT" "PATCH"} and not starts_with(lower(http.request.headers["content-type"][0]), "application/json"))`
   - Action: **Block** (`415` defense before Uvicorn)
3. **WAF-03: Protect Guest Web Bundle & Block Direct File Probing**
   - Expression: `(http.request.uri.path contains ".." or starts_with(http.request.uri.path, "/.env") or starts_with(http.request.uri.path, "/.git") or starts_with(http.request.uri.path, "/alembic"))`
   - Action: **Block**
4. **WAF-04: Managed Rules & Bot Fight Mode**
   - Enable **Cloudflare Managed Ruleset** + **OWASP Core Ruleset** (`Paranoia Level 2`).
   - Disable OWASP false-positive exclusions only if inspecting rich menu/note UTF-8 strings; never whitelist SQLi/XSS rules on `menuItemId`, `tableId`, or SQL header paths.
5. **WAF-05: Turnstile Verification on Public PIN Entry**
   - Set `TURNSTILE_SECRET_KEY` in production `.env`.
   - Cloudflare Turnstile widget token (`cf-turnstile-response` / `turnstile_token`) can be paired with Rule RL-01 after 2 failed PIN tries without impacting legitimate diners on 4G/5G.

---

## 5. Cache Rules (Zero Stale Financial / Cookie Caching)

Configure under **Caching -> Cache Rules**:

1. **Bypass Cache for API, WebSocket & Dynamic Guest Routes:**
   - Expression: `(starts_with(http.request.uri.path, "/api/") or starts_with(http.request.uri.path, "/ws") or starts_with(http.request.uri.path, "/r/") or http.request.uri.path in {"/healthz" "/readyz"})`
   - Cache eligibility: **Bypass cache** (`Cache-Control: no-store`). Never cache `/r/...` because guest auth state (`Set-Cookie`) and live table state must never be served from edge cache.
2. **Edge Cache Static Guest Assets:**
   - Expression: `(starts_with(http.request.uri.path, "/guest-assets/"))`
   - Edge TTL: 5 minutes (`Respect Origin`), Browser TTL: 5 minutes (`app.js`, `styles.css`, `theme-init.js`).

---

## 6. Cloudflare R2 Offsite Backup Bucket Policy (3-2-1 DR)

- Bucket: `plategrid-prod-dr-mumbai` (`APAC` / nearest Mumbai-compatible region hint)
- **Bucket Access:** Private (Block all public access), dedicated R2 API Token scoped strictly to `Object Read & Write` on this single bucket.
- **Paths & Lifecycle:**
  - `wal/<cluster>/...`: Retain **14 days** (covers 7-day PITR window + 7-day safety overlap).
  - `dumps/<cluster>/...`: Retain **35 days** nightly AES-256-GCM custom dumps.
- **Encryption:** Client-side AES-256-GCM authenticated encryption (`infra/backup/pg_backup_dr.py`) BEFORE bytes ever leave the VPS + R2 server-side encryption at rest.

---

## 7. Production Monitoring & Alert Thresholds

Probe `/healthz` (process alive) and `/readyz` (PostgreSQL `SELECT 1` + Redis `PING`) every **30s** from two regions:
- Page on-call if `/readyz` fails twice consecutively, `5xx` rate > `1%` over 5 minutes, PgBouncer pool saturation > `80%`, `pg_stat_archiver.failed_count` increases, or weekly `infra/backup/restore_verify.sh` returns non-zero.
