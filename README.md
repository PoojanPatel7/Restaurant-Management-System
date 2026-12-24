<div align="center">

# PlateGrid Local

**Offline-first, LAN-synced Restaurant Management System built with Flutter.**

POS Billing · Kitchen Display (KDS) · Floor Plan · QR Table Ordering · Menu Catalog · RBAC · P&L Reports

![Flutter](https://img.shields.io/badge/Flutter-Cross--Platform-008771?style=flat-square&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-%5E3.12.1-0175C2?style=flat-square&logo=dart&logoColor=white)
![State](https://img.shields.io/badge/Riverpod-2.6.1-008771?style=flat-square)
![Sync](https://img.shields.io/badge/LAN%20Sync-HTTP%20%2B%20WebSocket-B68524?style=flat-square)
![Mode](https://img.shields.io/badge/Internet-Not%20Required-14221A?style=flat-square)

<br />

<img src="docs/screenshots/02_dashboard_dark.png" alt="PlateGrid Local Command Center Dashboard" width="100%" />

</div>

---

## Why PlateGrid Local?

Most restaurant POS systems stop working when the internet drops or charge per-terminal monthly fees. **PlateGrid Local** runs **100% offline** on your restaurant's local Wi-Fi:

- **One Host, Zero Cloud:** Your counter PC runs an embedded HTTP + WebSocket server (`shelf` on port `8080`) backed by 9 atomic local JSON collections.
- **Multi-Device LAN Sync:** Waiter phones, kitchen displays, and cashier terminals sync live over your local network.
- **Instant Guest QR Ordering:** Diners scan a table QR code to open a self-contained web menu served straight from the host — no app install, no internet needed.
- **Dual-Mode Agave Teal & Antique Brass UI:** High-contrast Light (*Alabaster*) & Dark (*Deep Ink*) themes with instant liquid-reveal switching across desktop, tablet, and phone.

---

## Screenshots

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/01_login_dark.png" alt="Staff Login Console" />
      <br /><sub><b>Staff Login Console</b> — Quick PIN keypad, staff selector & LAN status</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/03_floor_plan_light.png" alt="Architectural Floor Plan (Light Mode)" />
      <br /><sub><b>Live Floor Plan (Light Mode)</b> — Architectural table layout & order inspector</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/04_kds_dark.png" alt="Kitchen Display System" />
      <br /><sub><b>Kitchen Display (KDS)</b> — Live station filters, SLA timers & audio chime</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/05_direct_bill_dark.png" alt="Direct Bill Counter POS" />
      <br /><sub><b>Direct Bill POS</b> — Quick counter/takeaway billing, GST & split payments</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/screenshots/06_menu_catalog_light.png" alt="3-Pane Menu Catalog" />
      <br /><sub><b>Menu Catalog (Light Mode)</b> — 3-pane category rail, bento cards & bulk edit</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/screenshots/07_qr_studio_dark.png" alt="QR Studio" />
      <br /><sub><b>QR Studio</b> — Signed table tents, stickers, A4 standees & batch PDF export</sub>
    </td>
  </tr>
  <tr>
    <td colspan="2" align="center">
      <img src="docs/screenshots/08_reports_dark.png" alt="Local Analytics & P&L Reports" width="85%" />
      <br /><sub><b>Reports &amp; P&amp;L</b> — Revenue trends, channel &amp; payment mix, cash drawer reconciliation &amp; PDF/CSV exports</sub>
    </td>
  </tr>
</table>

---

## Production Architecture

### 1. Offline LAN Topology & Sync Engine

```mermaid
flowchart LR
    subgraph Host["Counter Host PC (Single Source of Truth)"]
        direction TB
        UI["Flutter POS App<br/>Riverpod + GoRouter"]
        SRV["Embedded Shelf Server<br/>HTTP REST + WebSocket :8080"]
        WEB["Offline Customer Web App<br/>/order/&lt;tableId&gt; + qr.js"]
        DB[("Atomic JSON Storage<br/>9 Collections + Auto-Backup")]

        UI <-->|State & Mutations| DB
        UI <-->|Broadcast Events| SRV
        SRV <-->|Mutex-Guarded I/O| DB
        SRV --- WEB
    end

    subgraph Staff["Staff Terminals (Same Wi-Fi / LAN)"]
        W["Waiter Phone / Tablet<br/>/waiter · /waiter/verify"]
        K["Kitchen Display (KDS)<br/>/kds"]
        C["Cashier Counter<br/>/direct-bill · /bills"]
    end

    subgraph Guests["Diner Mobile Browsers"]
        QR["Table QR Scan<br/>HMAC-Signed URL"]
    end

    W <-->|"Bearer Auth + WS<br/>RFC1918 / .local"| SRV
    K <-->|"Bearer Auth + WS<br/>Live KOT Stream"| SRV
    C <-->|"Bearer Auth + WS<br/>Bills & Settlement"| SRV
    QR -->|"GET /order/&lt;tableId&gt;?sig=..."| WEB
```

### 2. Order-to-Settlement Lifecycle

```mermaid
flowchart LR
    Scan["Guest Scans Table QR<br/>or Waiter Opens Table"] --> Gate{"Waiter Approval<br/>Gate Enabled?"}
    Gate -->|Yes| Draft["Draft Cart Queue<br/>(/waiter/verify)"]
    Draft -->|Staff Verifies| KOT["KOT Dispatched<br/>to Kitchen KDS"]
    Gate -->|No| KOT
    Counter["Direct Counter / Takeaway<br/>(/direct-bill)"] --> KOT
    KOT -->|"New -> Preparing -> Ready -> Served"| Settle["Table Settlement / Pay<br/>Cash · UPI · Card · Split"]
    Settle --> Print["Thermal 58/80mm or A4 PDF<br/>+ P&L Reports & Audit Log"]
```

### 3. Security & Access Control Boundaries

```mermaid
flowchart TB
    Req["Incoming LAN Request / Login"] --> Net{"Private LAN Check<br/>RFC1918 / Loopback / .local"}
    Net -->|Public IP / Host Mismatch| Block["Blocked (403)"]
    Net -->|Valid LAN| Auth{"Auth Type"}
    Auth -->|Staff| Hash["Salted SHA-256 PIN/Password<br/>+ 5-Attempt Lockout<br/>+ 8h Bearer Token"]
    Auth -->|Guest QR| Hmac["HMAC-SHA256 Table Signature<br/>+ Rotating Key Version<br/>+ Client IP Binding"]
    Hash --> Rbac["Route & Action RBAC<br/>14 Guarded Routes + 15m Idle Lock"]
```

---

## Roles & Permissions

| Role | Default Route | Capabilities | Max Discount |
| :--- | :--- | :--- | :---: |
| **Admin / Owner** | `/dashboard` | Full POS, Menu, Tables, QR Studio, Reports, Staff & RBAC, LAN, Audit Logs | `100%` |
| **Manager** | `/dashboard` | Operations, Menu, Tables, QR Studio, Reports, Audit Logs, LAN & Backups | `25%` |
| **Cashier** | `/direct-bill` | Dashboard, Floor Plan, Direct Bill, Bills History, Table Settlement | `10%` |
| **Waiter** | `/waiter` | Floor Plan, Waiter POS, Customer QR Verification Queue | `0%` |
| **Kitchen Staff** | `/kds` | Live Kitchen Display System (KDS) & Ticket Bump | `0%` |

---

## Quick Start

```bash
# 1. Clone & install dependencies
git clone https://github.com/PoojanPatel7/Restaurant-Management-System.git
cd Restaurant-Management-System
flutter pub get

# 2. Run on desktop, mobile, or web
flutter run -d windows
# flutter run -d android
# flutter run -d chrome
```

### Default Demo Accounts

Seeded automatically on first launch (`lib/core/storage/json_database_seed.dart`) — **change before live use**:

| Role | Username | Password | Quick PIN |
| :--- | :--- | :--- | :---: |
| **Admin** | `admin` | `admin123` | `1234` |
| **Manager** | `manager` | `manager123` | `2222` |
| **Waiter** | `waiter` | `waiter123` | `3333` |
| **Kitchen** | `kitchen` | `kitchen123` | `4444` |
| **Cashier** | `cashier` | `cashier123` | `5555` |

---

## Project Layout & Storage

```text
lib/
├── main.dart                  # Offline font config & JsonDatabase bootstrap
├── app.dart                   # Theme reveal, LAN bridge, QR registry, 15m auto-lock
├── core/
│   ├── models/                # Tables, menu, orders/KOTs, bills, RBAC accounts, config
│   ├── navigation/            # GoRouter + RBAC route guards (14 routes)
│   ├── providers/             # Riverpod repositories & ThemeModeController
│   ├── storage/               # Atomic JSON DB (IO + Web) + 30m auto-backup scheduler
│   ├── theme/                 # Agave Teal & Antique Brass tokens + motion physics
│   └── widgets/               # AdaptiveShell, PgToast, PgAsyncAction, shared POS widgets
└── features/
    ├── accounts/              # Login console, staff management & RBAC dialogs
    ├── billing/               # Direct Bill, table settlement, history & PDF printing
    ├── customer_qr/           # Embedded offline QR web app & waiter verification
    ├── kds/                   # Kitchen Display System, timers & audio chime
    ├── lan_server/            # Shelf HTTP/WS host server, client sync & IP probe
    ├── logs/                  # Audit trail viewer & redacted CSV/JSON export
    ├── menu/                  # 3-pane menu catalog, categories & bulk editor
    ├── reports/               # Command center dashboard, P&L charts & CA PDF export
    ├── tables/                # Architectural floor plan & 3-column QR Studio
    └── waiter_orders/         # Waiter POS & add-order sheet
```

<details>
<summary><b>Local Storage, Windows Installer &amp; Verification Commands</b></summary>

<br />

- **Local Collections (`<AppData>/plategrid_data/`):** `config.json`, `accounts.json`, `menu.json`, `tables.json`, `sessions.json`, `kots.json`, `bills.json`, `expenses.json`, `logs.json` (plus `ui_prefs.json` for theme preference and rolling 30-minute backup snapshots).
- **Windows Installer:** Run `.\installer\build_setup.ps1` (requires Visual Studio Build Tools C++ & Inno Setup 6) to produce `build\installer\PlateGridLocal-Setup.exe`.
- **Checks:**
  ```bash
  flutter analyze
  flutter test
  ```

</details>

---

## Author

**Poojan Patel** — [@PoojanPatel7](https://github.com/PoojanPatel7)
