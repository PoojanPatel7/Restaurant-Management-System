<div align="center">

# PlateGrid Local

**An offline-first, LAN-synced Restaurant Management System built with Flutter.**

Point of Sale (POS) · Kitchen Display System (KDS) · QR Table Ordering · Floor Plan · Billing & Thermal Printing · Role-Based Access Control · Reports & Audit Logs

![Flutter](https://img.shields.io/badge/Flutter-Cross--Platform-02569B?style=flat-square&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-%5E3.12.1-0175C2?style=flat-square&logo=dart&logoColor=white)
![State](https://img.shields.io/badge/State-Riverpod%202.6.1-00A8E8?style=flat-square)
![Architecture](https://img.shields.io/badge/Mode-100%25%20Offline--First-2E7D32?style=flat-square)
![Platforms](https://img.shields.io/badge/Platforms-Windows%20%7C%20Android%20%7C%20iOS%20%7C%20macOS%20%7C%20Linux%20%7C%20Web-555555?style=flat-square)

</div>

---

## Table of Contents

- [Overview](#overview)
- [Key Features](#key-features)
- [Role Permissions (RBAC)](#role-permissions-rbac)
- [Architecture](#architecture)
- [Project Structure](#project-structure)
- [Tech Stack](#tech-stack)
- [Screenshots](#screenshots)
- [Getting Started](#getting-started)
- [Default Demo Credentials](#default-demo-credentials)
- [LAN Host/Client & Customer QR Setup](#lan-hostclient--customer-qr-setup)
- [Building & Windows Installer](#building--windows-installer)
- [Data Storage & Backups](#data-storage--backups)
- [Security Highlights](#security-highlights)
- [Testing](#testing)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [License](#license)
- [Author](#author)

---

## Overview

**PlateGrid Local** (`plategrid_local`) is a self-contained restaurant management application designed to run reliably **with zero internet access**. It disables runtime font fetching (`GoogleFonts.config.allowRuntimeFetching = false`), stores all operational data in local atomic JSON collections, and embeds a lightweight HTTP + WebSocket LAN server (`shelf`) right inside the host device.

One host machine (such as a Windows counter PC) acts as the single source of truth on your restaurant's Wi-Fi / LAN. Staff tablets and phones connect directly to the host over the local network, and diners scan table QR codes to browse the menu and submit orders from an offline web app served directly by the host—no cloud account, no monthly SaaS fees, and no external dependencies.

---

## Key Features

### Accounts & Authentication
- Multi-staff login with **username + password** or quick **PIN** authentication (salted SHA-256 hashes).
- Role-based account management (`accounts_management_screen.dart` & `account_form_dialog.dart`).
- Automatic **inactivity session lock** after 15 minutes (configurable via `PlateGridApp.idleLockTimeout`).
- Remote session revocation over WebSocket from the host.

### Floor Plan & Tables
- Interactive floor plan view (`floor_plan_screen.dart`) to manage dining tables and live occupancy status.
- Add, edit, and organize tables (`table_form_dialog.dart`).
- **QR Studio** (`qr_studio_screen.dart`) to generate table QR codes and export print-ready **PDF** QR sheets (`qr_pdf_service.dart`).

### Menu Management
- Manage categories and menu items (`category_manager_dialog.dart`, `menu_item_dialog.dart`, `menu_manager_screen.dart`).
- Built-in vegetarian / non-vegetarian indicator badges (`pg_veg_indicator.dart`).
- Changes propagate to connected staff devices and the offline customer QR menu.

### Waiter Ordering & Customer QR Self-Ordering
- Dedicated waiter order entry sheet and active orders console (`waiter_orders_screen.dart`, `waiter_add_order_sheet.dart`).
- Embedded **offline Customer QR Web App** (`customer_web_app.dart` + `pure_js_qr.dart`) served straight from the LAN host at `/order/<tableId>` with `/order/assets/qr.js`.
- **Waiter Verification Queue** (`waiter_verification_screen.dart`) so staff verify customer-submitted QR sessions/orders before they hit the kitchen.

### Kitchen Display System (KDS)
- Live kitchen ticket board (`kds_screen.dart`, `kds_ticket_card.dart`).
- **Audio chime** notification on incoming tickets (`kds_audio_chime.dart`).
- Real-time order updates synced over the local WebSocket bridge.

### Billing & Printing
- **Direct Bill** screen for quick counter/takeaway checkout (`direct_bill_screen.dart`).
- **Table Settlement Sheet** for closing dine-in table sessions (`table_settlement_sheet.dart`).
- Dedicated **Bill Calculator** (`bill_calculator.dart`) with role-capped discount permissions.
- Full **Bills History** (`bills_history_screen.dart`).
- **PDF & receipt printing** powered by `pdf` and `printing` (`bill_printer_service.dart`).

### Reports, Dashboard & Expenses
- **Dashboard Overview** (`dashboard_overview_screen.dart`) with key operational metrics.
- **Reports & Analytics** (`reports_screen.dart`, `reports_calculator.dart`, `reports_charts.dart`).
- Expense tracking (`expense_form_dialog.dart`).

### Audit Logs
- Immutable-style local audit trail stored in `logs.json` (`audit_logs_screen.dart`).
- Records actor name, role, and actions across the system with atomic appends.

### LAN Host / Client Sync
- Built-in host server and client sync manager (`lan_management_screen.dart`, `lan_host_server_io.dart`, `lan_client_service.dart`).
- HTTP REST + WebSocket sync on a configurable local port (default: **`8080`**).
- Automatic local IP discovery (`network_info_plus`, `lan_ip_probe_io.dart`).
- Optional masking of the host IP inside the UI (`maskHostIpInUi`).

### Adaptive Cross-Platform UI
- Responsive navigation shell (`adaptive_shell.dart`, `pg_responsive_layout.dart`) tailored for desktop POS monitors, tablets, and phones.
- Custom design system (`plategrid_theme.dart`) with reusable `pg_*` UI components and Lucide icons.

---

## Role Permissions (RBAC)

Defined in `lib/core/models/user_account.dart` (`UserRole` and `UserPermissions.defaultsForRole`) and enforced in `lib/core/navigation/app_router.dart`:

| Permission / Capability | Admin / Owner | Manager | Cashier | Waiter | Kitchen Staff |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Make Direct Bill** | ✅ | ✅ | ✅ | ❌ | ❌ |
| **Apply Discount** (Max %) | ✅ (100%) | ✅ (25%) | ✅ (10%) | ❌ (0%) | ❌ (0%) |
| **Void Item** | ✅ | ✅ | ❌ | ❌ | ❌ |
| **Edit Menu** | ✅ | ✅ | ❌ | ❌ | ❌ |
| **Manage Tables & QR Studio** | ✅ | ✅ | ❌ | ❌ | ❌ |
| **Verify Customer Session** | ✅ | ✅ | ✅ | ✅ | ❌ |
| **Close Table Session** | ✅ | ✅ | ✅ | ❌ | ❌ |
| **Access Reports** | ✅ | ✅ | ❌ | ❌ | ❌ |
| **Manage LAN & Backups** | ✅ | ✅ | ❌ | ❌ | ❌ |
| **Manage Staff Accounts** | ✅ | ❌ | ❌ | ❌ | ❌ |
| **Default Landing Route** | `/dashboard` | `/dashboard` | `/direct-bill` | `/waiter` | `/kds` |

**Route access overview:**
- `/dashboard`: Admin, Manager, Cashier
- `/tables`: All roles except Kitchen
- `/waiter`, `/waiter/verify`: Admin, Manager, Waiter (and permitted roles)
- `/kds`: Admin, Manager, Kitchen
- `/direct-bill`: Admin or `canMakeDirectBill`
- `/bills`: Admin, Manager, Cashier, or `canAccessReports`
- `/menu`: Admin or `canEditMenu`
- `/qr-studio`: Admin or `canManageTables`
- `/reports`: Admin or `canAccessReports`
- `/accounts`: Admin or `canManageAccounts`
- `/logs`: Admin, Manager
- `/lan`: Admin or `canManageLanAndBackups`

> Individual accounts also store fine-grained `UserPermissions` flags, so admins can customize permissions per staff member.

---

## Architecture

```mermaid
flowchart LR
    subgraph Host["Host Device (e.g. Counter Windows PC)"]
        UI["Flutter UI<br/>(Riverpod + go_router)"]
        DB[("Local JSON Database<br/>9 Atomic .json Collections")]
        SRV["Embedded Shelf Server<br/>HTTP + WebSocket (Port 8080)"]
        QRB["Offline Customer Web Bundle<br/>/order/&lt;tableId&gt;"]
        BKP[("Auto Backups<br/>(every 30 min)")]

        UI <--> DB
        UI <--> SRV
        SRV <--> DB
        SRV --- QRB
        DB --> BKP
    end

    subgraph Staff["Staff Devices (LAN)"]
        W["Waiter Phone / Tablet"]
        K["Kitchen Display (KDS)"]
        C["Cashier Terminal"]
    end

    subgraph Diners["Customer Phones (Restaurant Wi-Fi)"]
        P["Browser via Table QR Code"]
    end

    W <-->|"HTTP + WebSocket<br/>(RFC1918 / .local)"| SRV
    K <-->|"HTTP + WebSocket<br/>(RFC1918 / .local)"| SRV
    C <-->|"HTTP + WebSocket<br/>(RFC1918 / .local)"| SRV
    P -->|"GET /order/&lt;tableId&gt;"| SRV
```

- **IO platforms** (Windows, Android, iOS, macOS, Linux) use `json_database_io.dart` and `lan_host_server_io.dart`.
- **Web** uses conditional exports with `json_database_web.dart` and a stub host server (`lan_host_server_web.dart`) so the project compiles across all Flutter targets.

---

## Project Structure

```text
lib/
├── main.dart                     # App entrypoint (offline fonts + JsonDatabase init)
├── app.dart                      # PlateGridApp (theme, QR bundle, LAN bridge, 15m auto-lock)
├── core/
│   ├── models/                   # Bill, menu, order, table, user, config, system models
│   ├── navigation/               # app_router.dart (go_router + RBAC route guards)
│   ├── providers/                # Riverpod state & repository providers
│   ├── storage/                  # Local JSON DB (IO + Web) & initial seed data
│   ├── theme/                    # plategrid_theme.dart
│   ├── utils/                    # Security/HMAC, validators, formatters, CSV/JSON helpers
│   └── widgets/                  # Adaptive shell & reusable pg_* UI components
└── features/
    ├── accounts/                 # Login, staff account CRUD & RBAC dialogs
    ├── billing/                  # Direct bill, table settlement, calculator, history, printing
    ├── customer_qr/              # Offline QR web bundle, QR service & waiter verification
    ├── kds/                      # Kitchen Display System, ticket cards & audio chime
    ├── lan_server/               # Embedded shelf host, WS client, IP probe & LAN console
    ├── logs/                     # Audit logs viewer
    ├── menu/                     # Categories & menu items management
    ├── reports/                  # Dashboard overview, reports calculator, charts & expenses
    ├── tables/                   # Floor plan, table dialog, QR Studio & PDF export
    └── waiter_orders/            # Waiter orders console & add-order sheet

installer/
├── build_setup.ps1               # PowerShell script to build Windows Release + installer
└── plategrid_local.iss           # Inno Setup 6 script -> PlateGridLocal-Setup.exe

test/
├── accounts_logs_test.dart
├── billing_test.dart
├── customer_qr_test.dart
├── e2e_plategrid_test.dart
├── json_database_test.dart
├── kds_waiter_test.dart
├── lan_server_test.dart
├── menu_tables_test.dart
├── reports_responsive_test.dart
├── security_hardening_test.dart
└── widget_test.dart
```

> `dinedesk_pos_live_restaurant_management_system_3.html` — an earlier standalone HTML prototype of the POS UI, kept for reference.

---

## Tech Stack

| Category | Packages / Tools |
| :--- | :--- |
| **Framework & Language** | Flutter, Dart SDK `^3.12.1` |
| **State Management** | `flutter_riverpod: 2.6.1` |
| **Routing** | `go_router: ^17.5.0` |
| **Embedded LAN Server & Sync** | `shelf`, `shelf_router`, `shelf_web_socket`, `shelf_static`, `web_socket_channel`, `http`, `network_info_plus` |
| **QR Codes & Scanning** | `qr_flutter`, `mobile_scanner` |
| **PDF & Printing** | `pdf`, `printing` |
| **Security & IDs** | `crypto` (SHA-256, HMAC-SHA256, secure random salts/tokens), `uuid` |
| **Files & Sharing** | `path_provider`, `file_picker`, `share_plus` |
| **UI & Formatting** | `lucide_icons_flutter`, `google_fonts` (offline mode), `intl`, `cupertino_icons` |
| **Windows Packaging** | Visual Studio Build Tools 2022 (C++) + Inno Setup 6 |

---

## Screenshots

> Screenshots coming soon. Add captured images under `docs/screenshots/` and reference them here (e.g., Login, Dashboard, Floor Plan, Waiter Orders, KDS, Direct Bill, QR Studio, and Customer QR Web App).

---

## Getting Started

### Prerequisites

- **Flutter SDK** compatible with Dart `^3.12.1`
- Platform tooling for your target:
  - **Windows**: Visual Studio 2022 / Build Tools with *Desktop development with C++* and Windows 10/11 SDK
  - **Android**: Android Studio / Android SDK
  - **macOS / iOS**: Xcode (macOS only)
  - **Web**: Google Chrome

### Installation & Run

```bash
# 1. Clone the repository
git clone https://github.com/PoojanPatel7/Restaurant-Management-System.git
cd Restaurant-Management-System

# 2. Install dependencies
flutter pub get

# 3. Run on your preferred platform
flutter run -d windows
# or: flutter run -d chrome
# or: flutter run -d android
```

---

## Default Demo Credentials

On first launch, `lib/core/storage/json_database_seed.dart` seeds the following demo accounts with salted secret hashes:

| Role | Username | Password | PIN |
| :--- | :--- | :--- | :--- |
| **Admin / Owner** | `admin` | `admin123` | `1234` |
| **Manager** | `manager` | `manager123` | `2222` |
| **Waiter** | `waiter` | `waiter123` | `3333` |
| **Kitchen Staff** | `kitchen` | `kitchen123` | `4444` |
| **Cashier** | `cashier` | `cashier123` | `5555` |

> **Security Warning:** These default credentials are strictly for initial setup and testing. **Change all passwords and PINs immediately** (and disable any unused accounts) from the **Accounts** screen before deploying in a live restaurant.

---

## LAN Host/Client & Customer QR Setup

1. **Start the Host Server:**
   - Sign in as an **Admin** or **Manager** on the primary counter machine.
   - Open the **LAN** screen (`/lan`) and start the embedded host server (default port: `8080`, configurable via `lanPort`).
   - Note the local LAN IP address and port displayed on the host (allow port `8080` through your OS firewall on private networks if prompted).
2. **Connect Staff Client Devices:**
   - Ensure staff phones/tablets are connected to the same restaurant Wi-Fi / LAN.
   - Enter the host's local IP and port (must be a private RFC1918 address, loopback, or `.local` hostname) and sign in with the staff account's credentials.
3. **Enable Customer QR Ordering:**
   - Open **QR Studio** (`/qr-studio`) to generate and print table QR codes as PDF sheets.
   - Customers connected to the restaurant Wi-Fi scan their table's QR code to open the offline ordering web app at:
     `http://<host-ip>:<port>/order/<tableId>`
   - Submitted orders arrive in the **Waiter Verification** queue (`/waiter/verify`) for staff approval before moving to the KDS.

---

## Building & Windows Installer

### Release Builds

```bash
flutter build windows --release   # Windows x64 executable
flutter build apk --release       # Android APK
flutter build web --release       # Web build
```

### Shareable Windows Installer (`PlateGridLocal-Setup.exe`)

The project includes an automated PowerShell build script and Inno Setup 6 configuration:

1. Install **Visual Studio Build Tools 2022** with *Desktop development with C++* and a Windows 10/11 SDK.
2. Install **Inno Setup 6**:
   ```powershell
   winget install JRSoftware.InnoSetup --scope user
   ```
3. Run the build script from the repository root:
   ```powershell
   .\installer\build_setup.ps1
   ```

This builds the Windows x64 release binary, bundles the MSVC x64 CRT runtime DLLs (`Microsoft.VC143.CRT`) so target PCs do not need Visual Studio Build Tools, and compiles a single offline installer at:

```text
build\installer\PlateGridLocal-Setup.exe
```

> Local database files under `<AppData>\plategrid_data\` are **never deleted** during upgrades or uninstalls, keeping restaurant records safe.

---

## Data Storage & Backups

On desktop and mobile platforms, PlateGrid Local stores **9 independent JSON collections** inside `<AppData>\plategrid_data\` using atomic file writes (schema version `1`):

| Collection File | Contents |
| :--- | :--- |
| `config.json` | Restaurant configuration, LAN port, backup interval, Wi-Fi/QR settings |
| `accounts.json` | Staff accounts, salted PIN/password hashes, RBAC permission flags |
| `menu.json` | Menu categories and menu items |
| `tables.json` | Dining tables and floor layout data |
| `sessions.json` | Active and historical table sessions |
| `kots.json` | Kitchen Order Tickets (KOTs) |
| `bills.json` | Completed and historical bills |
| `expenses.json` | Recorded restaurant expenses |
| `logs.json` | Audit log entries |

- **Automatic Backups:** Snapshots are created automatically every **30 minutes** by default (`autoBackupIntervalMinutes: 30`), retaining up to **14 snapshots** (`defaultMaxSnapshots`).
- **Backup Validation & Limits:** Backups follow `plategrid_<timestamp>_<reason>.json` naming and enforce a maximum backup size of **25 MB**.
- **Import / Export:** Supports JSON and CSV utilities (`csv_json_utils.dart`) for data portability.

---

## Security Highlights

- **Salted Cryptographic Hashing:** Passwords and PINs are hashed with cryptographically secure random 16-byte salts (`Random.secure()`) via `crypto`.
- **HMAC-SHA256 & Redaction Helpers:** Integrity checks and sensitive-field redaction in `security_utils.dart`.
- **Strict Local-Network Validation:** LAN client connections enforce RFC1918 private IPs, loopback, or `.local` hostnames only (`PgValidators.isAllowedLanHost`).
- **Request & Frame Size Limits:** Host server enforces strict payload caps—`64 KB` public body, `2 MB` staff body, `4 MB` table body, and `64 KB` WebSocket frame.
- **Session Hygiene:** 15-minute idle auto-lock, bearer token handling, and host-initiated WebSocket disconnect/revocation (`4000` / `4003`).
- **Zero External Requests:** No cloud APIs, telemetry, or runtime font downloads.

---

## Testing

Run the full automated test suite (unit, storage, LAN server, billing, customer QR, KDS, RBAC, security hardening, and end-to-end tests):

```bash
flutter test
```

Run a specific test suite, for example:

```bash
flutter test test/billing_test.dart
flutter test test/lan_server_test.dart
flutter test test/security_hardening_test.dart
flutter test test/e2e_plategrid_test.dart
```

Run static analysis:

```bash
flutter analyze
```

---

## Roadmap

- Add UI screenshots and a demo walkthrough GIF under `docs/screenshots/`.
- Expand thermal printer profile presets (58mm / 80mm ESC/POS tuning).
- Multi-language / localization support for menus and receipts.
- Optional scheduled backup export to a removable USB drive.
- Enhanced tax/GST slab reporting and end-of-day Z-report export.

---

## Contributing

Contributions, bug reports, and feature suggestions are welcome!

1. Fork the repository.
2. Create a feature branch: `git checkout -b feat/your-feature`
3. Make your changes and run `flutter analyze` and `flutter test`.
4. Commit your changes with a clear message and open a Pull Request.

---

## License

No `LICENSE` file is currently included in this repository. All rights reserved by the author unless a license is added later.

---

## Author

**Poojan Patel** — [@PoojanPatel7](https://github.com/PoojanPatel7)
