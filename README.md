<div align="center">

# Dawatos

**Smart Restaurant. Seamless Orders.**

**An offline-first Restaurant Management System (POS, KDS & Billing) paired with a Firebase Cloud-Hosted Live QR Web Menu — built with Flutter.**

Point of Sale (POS) · Kitchen Display System (KDS) · Cloud-Hosted QR Web Menu · All-in-One QR Scanner · Pre-Booked Tables · Restaurant Profile · Floor Plan · Billing & Thermal Printing · RBAC · Reports & Audit Logs

![Version](https://img.shields.io/badge/Version-1.3.0-1D4ED8?style=flat-square)
![Flutter](https://img.shields.io/badge/Flutter-Cross--Platform-02569B?style=flat-square&logo=flutter&logoColor=white)
![Dart](https://img.shields.io/badge/Dart-%5E3.12.1-0175C2?style=flat-square&logo=dart&logoColor=white)
![State](https://img.shields.io/badge/State-Riverpod%202.6.1-00A8E8?style=flat-square)
![Hosting](https://img.shields.io/badge/Web%20Menu-Firebase%20Hosting%20%2B%20Firestore-FFCA28?style=flat-square&logo=firebase&logoColor=black)
![Platforms](https://img.shields.io/badge/Platforms-Windows%20%7C%20Android%20%7C%20iOS%20%7C%20macOS%20%7C%20Linux%20%7C%20Web-555555?style=flat-square)

</div>

---

## Table of Contents

- [What's New in v1.3.0](#whats-new-in-v130)
- [Overview](#overview)
- [Key Features](#key-features)
- [Role Permissions (RBAC)](#role-permissions-rbac)
- [Architecture](#architecture)
- [Project Structure](#project-structure)
- [Tech Stack](#tech-stack)
- [Getting Started](#getting-started)
- [Default Demo Credentials](#default-demo-credentials)
- [Cloud Hosted Web Menu & Customer QR Flow](#cloud-hosted-web-menu--customer-qr-flow)
- [Building APK & Windows PC Setup Installer](#building-apk--windows-pc-setup-installer)
- [Data Storage & Backups](#data-storage--backups)
- [Security Highlights](#security-highlights)
- [Testing](#testing)
- [Roadmap](#roadmap)
- [Contributing](#contributing)
- [License](#license)
- [Author](#author)

---

## What's New in v1.3.0

Highlights merged into `main` from `qr_order_system_web_hosting` and `dawatos_landing_animation_redesign`:

- **✨ Dawatos Brand Identity & Cold-Start Landing Intro (`DawatosIntroGate`)**:
  - New white-theme **Signature Cloche Reveal** animated intro on cold start (`lib/core/branding/`) with animated emblem, wordmark, sparkle burst, and tagline (*"Smart Restaurant. Seamless Orders."*), plus an on-demand **Replay Intro** button on the login screen.
  - Updated launcher icons and splash screens across Android (adaptive + round icons), Windows (`dawatos.exe` & branded Inno Setup wizard banners), iOS, macOS, and Web.
- **🎨 Aurora Login Console & Liquid Theme Reveal**:
  - Living Light & Dark aurora sign-in backdrop (`login_backdrop.dart`) with Dawatos navy/indigo & amber brand accents, animated shift clock with service-shift badge, and circular liquid-wave Light/Dark theme transitions (`PgThemeRevealHost`) with rotating sun/moon pills.
- **🌐 Firebase Cloud-Hosted Live Web Menu (`customer_web/` + `/web-menu`)**:
  - Replaced the legacy local-Wi-Fi LAN server with a cloud-hosted **Firebase Hosting + Cloud Firestore** customer web menu (`https://plategrid-live-menu-2026.web.app`).
  - Diners can scan a table QR code from **any phone over mobile data or Wi-Fi** (no restaurant Wi-Fi required), browse the live menu in Light or Dark mode, build their cart, and display a compact offline-verifiable **Customer Order QR (`PGO` v2)** for their waiter.
  - Added the **Web Menu & Backups** screen (`/web-menu`) and **Menu Live Sync Banner** (`menu_live_sync_banner.dart`) to track unsynced menu/table/profile edits and push them live to Firestore in one click.
- **📱 All-in-One Waiter Scan & Start Order + Centered Mobile Scan QR Footer**:
  - Unified `/waiter/verify` (**Scan & Order**) scanner recognizes both **Table QR codes** (to select a table, start an order, or toggle pre-booking) and **Customer Cart Order QR codes** (`PGO` v2 JSON) to verify and dispatch KOTs straight to the kitchen.
  - Added a prominent centered **Scan QR** action button in the mobile bottom navigation bar (`_MobileCenterQrBottomBar`) for rapid one-handed floor service.
- **📅 Pre-Booked Tables with Live Web Sync**:
  - Staff can reserve tables via `pre_book_table_dialog.dart` (guest name, booking time, note), visibly reflected on the architectural floor plan and synced live to Cloud Firestore for guests scanning that table.
- **🏪 Restaurant Profile & Custom Logo (`/profile`)**:
  - New **Resto Profile** screen (`restaurant_profile_screen.dart`) to configure restaurant name, tagline, mobile number, GSTIN, address, and upload a custom restaurant logo displayed across the POS sidebar, login console, printed bills, and hosted web menu.
- **🔔 Apple HIG Redesign, Split-Timing KOT Lock & Waiter Pickup Alerts**:
  - Upgraded modular Apple HIG UI, global ready-to-serve pickup alerts & bell button in the shell, anti-double-click async controls (`PgAsyncAction`), and `PgToast` overlay notifications.
- **📦 Updated Packaging (`v1.3.0+4`)**:
  - Windows desktop executable renamed to **`dawatos.exe`** with branded offline installer **`Dawatos-Setup.exe`** and Android release APK **`Dawatos-v1.3.0.apk`**.

---

## Overview

**Dawatos** (package `plategrid_local`) is a cross-platform restaurant management system built around an **offline-first local POS core** combined with an **on-demand Firebase cloud-hosted customer web menu**.

- **Counter POS, Floor Plan, KDS, Billing & Reports** run locally on atomic JSON collections (`<AppData>\plategrid_data\`) with zero runtime font downloads (`GoogleFonts.config.allowRuntimeFetching = false`), ensuring uninterrupted dining-room service even if internet connectivity drops.
- **Customer QR Self-Ordering** is powered by a lightweight static web app (`customer_web/`) deployed to **Firebase Hosting** and backed by **Cloud Firestore**. Whenever an Admin or Manager edits the menu, table pre-bookings, or restaurant profile, they push a live snapshot to Firestore in one click—guests immediately see updated dishes, prices, availability, and custom restaurant branding from any phone.

---

## Key Features

### Accounts, Branding & Authentication
- Cold-start **Dawatos Landing Intro** animation (`DawatosIntroGate`) with automatic bypass for reduced-motion accessibility settings and widget tests, plus a **Replay Intro** button.
- Multi-staff login with **Quick PIN** (including PIN-only auto-match and hardware keyboard `0–9` support) or **username + password** (salted SHA-256 hashes + brute-force lockout timer).
- Role-based account management (`accounts_management_screen.dart` & `account_form_dialog.dart`).
- Automatic **15-minute inactivity session lock** (configurable via `PlateGridApp.idleLockTimeout`).

### Floor Plan, Pre-Booked Tables & QR Studio
- Architectural interactive **Live Floor Plan** (`floor_plan_screen.dart`) showing free, occupied, pre-booked, and billing tables with live guest counts and KOT badges.
- **Pre-Book Table** flow (`pre_book_table_dialog.dart`) with guest name, time, and notes, automatically synced to the live hosted web menu.
- **QR Studio** (`qr_studio_screen.dart`) to generate table QR codes pointing to your live hosted web menu URL and export print-ready **PDF** QR tent/sheet layouts (`qr_pdf_service.dart`).

### Menu Management & Live Cloud Sync
- Manage categories, dishes, pricing, stock availability, and veg/non-veg indicators (`menu_manager_screen.dart`, `menu_item_dialog.dart`, `category_manager_dialog.dart`).
- **Menu Live Sync Banner** (`menu_live_sync_banner.dart`) tracks pending local changes and lets staff push updates directly to Firebase Cloud Firestore (`cloud_menu_sync_service.dart`).

### Waiter Ordering & All-in-One QR Verification
- Waiter orders console (`waiter_orders_screen.dart`, `waiter_add_order_sheet.dart`) with ready-to-serve pickup alerts (`ready_pickup_dialog.dart`).
- **All-in-One Scan & Order** (`waiter_verification_screen.dart`): scan either a **Table QR** (open/manage table or pre-book) or a **Guest Cart Order QR (`PGO` v2)** generated by `customer_web/` to confirm items into a Kitchen Order Ticket (KOT).
- Dedicated centered **Scan QR** button in the mobile bottom bar (`adaptive_shell.dart`).

### Kitchen Display System (KDS)
- Live kitchen ticket board (`kds_screen.dart`, `kds_ticket_card.dart`, `kds_header_bar.dart`) with fullscreen focus mode and split-timing KOT locking.
- **Audio chime** notifications (`kds_audio_chime.dart`) for new tickets and ready-to-serve waiter alerts.

### Billing & Printing
- **Direct Bill** (`direct_bill_screen.dart`) with `F2` shortcut for fast counter/takeaway checkout.
- **Table Settlement Sheet** (`table_settlement_sheet.dart`) and **Bills History** (`bills_history_screen.dart`) with full CRUD and role-capped discount rules (`bill_calculator.dart`).
- **PDF & Thermal Receipt Printing** (58mm, 80mm, and A4 GST/Non-GST/Voided) powered by `pdf` and `printing` (`bill_printer_service.dart`).

### Restaurant Profile (`/profile`)
- Manage restaurant display name, tagline, phone, address, GSTIN, and upload a **custom restaurant logo** (`restaurant_profile_screen.dart`) that syncs to the sidebar, login console, bills, and hosted web menu.

### Reports, Dashboard, Expenses & Audit Logs
- **Dashboard Command Center** (`dashboard_overview_screen.dart`) with revenue KPIs, floor minimap, and live audit feed.
- **Reports & P&L** (`reports_screen.dart`, `reports_calculator.dart`, `reports_charts.dart`) with expense tracking (`expense_form_dialog.dart`) and PDF export.
- Append-only **Audit Logs** (`audit_logs_screen.dart`) stored in `logs.json`.

### Adaptive Cross-Platform UI & Dual Theme
- Responsive navigation shell (`adaptive_shell.dart`) adapting across desktop (`>= 1024px`), tablet (`600–1023px`), and mobile (`< 600px`).
- Seamless **Light & Dark** mode across both the Flutter app (with liquid-wave `PgThemeReveal`) and the hosted `customer_web/` menu.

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
| **Verify Customer QR / Scan & Order** | ✅ | ✅ | ✅ | ✅ | ❌ |
| **Close Table Session** | ✅ | ✅ | ✅ | ❌ | ❌ |
| **Access Reports & P&L** | ✅ | ✅ | ❌ | ❌ | ❌ |
| **Manage Web Menu & Backups** | ✅ | ✅ | ❌ | ❌ | ❌ |
| **Manage Resto Profile** | ✅ | ✅ | ❌ | ❌ | ❌ |
| **Manage Staff Accounts** | ✅ | ❌ | ❌ | ❌ | ❌ |
| **Default Landing Route** | `/dashboard` | `/dashboard` | `/direct-bill` | `/waiter` | `/kds` |

**Route access overview (15 routes):**
- `/login`: Public sign-in console
- `/dashboard`: Admin, Manager, Cashier
- `/tables`: All roles except Kitchen
- `/waiter`, `/waiter/verify`: Admin, Manager, Waiter, or `canVerifyCustomerSession`
- `/kds`: Admin, Manager, Kitchen
- `/direct-bill`: Admin or `canMakeDirectBill`
- `/bills`: Admin, Manager, Cashier, `canMakeDirectBill`, or `canAccessReports`
- `/menu`: Admin or `canEditMenu`
- `/qr-studio`: Admin or `canManageTables`
- `/reports`: Admin or `canAccessReports`
- `/accounts`: Admin or `canManageAccounts`
- `/logs`: Admin, Manager
- `/profile`: Admin, Manager
- `/web-menu`: Admin or `canManageWebMenuAndBackups`

> Individual accounts also store fine-grained `UserPermissions` flags so admins can customize permissions per staff member.

---

## Architecture

```mermaid
flowchart LR
    subgraph POS["Dawatos POS App (Windows / Android / iOS / macOS / Linux / Web)"]
        UI["Flutter UI<br/>(Riverpod + go_router + Dawatos Branding)"]
        DB[("Local JSON Database<br/>9 Atomic .json Collections")]
        SYNC["CloudMenuSyncService<br/>(Firestore REST Push)"]
        SCAN["All-in-One Waiter Scanner<br/>(Table QR + PGO v2 Cart QR)"]
        BKP[("Auto Backups<br/>(every 30 min)")]

        UI <--> DB
        UI --> SYNC
        UI <--> SCAN
        DB --> BKP
    end

    subgraph Cloud["Firebase Cloud (plategrid-live-menu-2026)"]
        FS[("Cloud Firestore<br/>Live Menu, Tables & Profile")]
        HOST["Firebase Hosting<br/>customer_web/ (Light & Dark Web App)"]
        HOST <--> FS
    end

    subgraph Guests["Diner Phones (Any Network / Mobile Data)"]
        WEB["Scan Table QR -> Browse Menu<br/>-> Build Cart -> Show Order QR (PGO v2)"]
    end

    SYNC -->|"Push Live Snapshot"| FS
    WEB -->|"HTTPS"| HOST
    WEB -.->|"Waiter Scans Guest Phone QR"| SCAN
```

- **IO platforms** (Windows, Android, iOS, macOS, Linux) persist data via `json_database_io.dart` under `<AppData>\plategrid_data\`.
- **Web** uses conditional exports (`json_database_web.dart`) so the project compiles cleanly across every Flutter target.

---

## Project Structure

```text
lib/
├── main.dart                     # App entrypoint (offline fonts + JsonDatabase init)
├── app.dart                      # PlateGridApp (DawatosIntroGate, theme reveal, auto-backup, 15m auto-lock)
├── core/
│   ├── branding/                 # Dawatos intro animation, emblem, wordmark, SVG paths & metrics
│   ├── models/                   # Bill, menu, order, table, user, restaurant config & system models
│   ├── navigation/               # app_router.dart (go_router + 15 routes + RBAC guards + pickup alerts)
│   ├── providers/                # Riverpod state & repository providers
│   ├── storage/                  # Local JSON DB (IO + Web) & initial seed data
│   ├── theme/                    # plategrid_theme.dart & pg_motion.dart (Apple HIG Light/Dark tokens)
│   ├── utils/                    # Security/HMAC, validators, formatters, CSV/JSON helpers
│   └── widgets/                  # Adaptive shell (centered mobile QR bar), PgThemeReveal, pg_* widgets
└── features/
    ├── accounts/                 # Aurora Login console, staff account CRUD & RBAC dialogs
    ├── billing/                  # Direct bill, table settlement, calculator, history & PDF printing
    ├── customer_qr/              # PGO v2 QR parser/service & All-in-One Waiter Scan & Order screen
    ├── kds/                      # Kitchen Display System, ticket cards, header bar & audio chime
    ├── logs/                     # Master-detail Audit Logs ledger
    ├── menu/                     # Categories, menu items & Menu Live Sync Banner
    ├── profile/                  # Restaurant Profile & custom logo upload screen
    ├── reports/                  # Dashboard command center, P&L calculator, charts & expenses
    ├── tables/                   # Architectural Floor Plan, Pre-Book dialog, QR Studio & PDF export
    ├── waiter_orders/            # Waiter POS console & add-order sheet
    └── web_menu_backups/         # CloudMenuSyncService, Web Menu & Backups console, auto-backup utils

customer_web/                     # Firebase Hosting guest web app (Light/Dark menu + offline QR cart)
├── index.html
├── styles.css
├── app.js
└── qr.js

assets/branding/                  # Dawatos app icon, mark & wordmark bitmaps

installer/
├── build_setup.ps1               # PowerShell script -> Windows Release (dawatos.exe) + Dawatos-Setup.exe
├── plategrid_local.iss           # Inno Setup 6 script (v1.3.0)
├── wizard_large.bmp              # Branded Inno Setup sidebar banner
└── wizard_small.bmp              # Branded Inno Setup header graphic

tools/
└── generate_brand_assets.py      # Brand icon & splash asset generator script

firebase.json / .firebaserc / firestore.rules / firestore.indexes.json

test/                             # 22 test files (174 tests)
├── accounts_logs_test.dart
├── billing_test.dart
├── cloud_menu_sync_test.dart
├── customer_qr_test.dart
├── dashboard_command_center_test.dart
├── dawatos_branding_test.dart
├── dawatos_features_test.dart
├── e2e_plategrid_test.dart
├── floor_plan_architectural_test.dart
├── floor_plan_minimal_test.dart
├── json_database_test.dart
├── kds_ui_upgrade_test.dart
├── kds_waiter_test.dart
├── login_console_theme_test.dart
├── menu_catalog_ui_test.dart
├── menu_tables_test.dart
├── pg_async_action_test.dart
├── reports_responsive_test.dart
├── security_hardening_test.dart
├── theme_reveal_test.dart
├── ui_motion_toast_test.dart
└── widget_test.dart
```

> `dinedesk_pos_live_restaurant_management_system_3.html` — an earlier standalone HTML prototype of the POS UI, kept for reference.

---

## Tech Stack

| Category | Packages / Tools |
| :--- | :--- |
| **Framework & Language** | Flutter `3.44+`, Dart SDK `^3.12.1` |
| **State Management** | `flutter_riverpod: 2.6.1` |
| **Routing** | `go_router: ^17.5.0` |
| **Cloud Menu Hosting & Sync** | Firebase Hosting (`customer_web/`), Cloud Firestore REST API (`http: ^1.7.0`) |
| **QR Codes & Scanning** | `qr_flutter: ^4.1.0`, `mobile_scanner: ^7.5.1` |
| **PDF & Printing** | `pdf: ^3.14.0`, `printing: ^5.16.0` |
| **Security & IDs** | `crypto: ^3.0.8` (salted SHA-256, HMAC-SHA256), `uuid: ^4.7.0` |
| **Files & Sharing** | `path_provider: ^2.1.6`, `file_picker: ^13.6.3`, `share_plus: ^13.3.1` |
| **UI & Formatting** | `lucide_icons_flutter: ^4.0.5`, `google_fonts: ^8.2.1` (offline mode), `intl: ^0.20.3`, `cupertino_icons` |
| **Windows Packaging** | Visual Studio Build Tools 2022 (C++ / Windows SDK) + Inno Setup 6 |

---

## Getting Started

### Prerequisites

- **Flutter SDK** compatible with Dart `^3.12.1`
- Platform tooling for your target:
  - **Windows**: Visual Studio 2022 / Build Tools with *Desktop development with C++* and Windows 10/11 SDK
  - **Android**: Android Studio / Android SDK (JDK 17)
  - **macOS / iOS**: Xcode (macOS only)
  - **Web**: Google Chrome
- *(Optional, for deploying `customer_web/` updates)*: Firebase CLI (`npm install -g firebase-tools`)

### Installation & Run

```bash
# 1. Clone the repository
git clone https://github.com/PoojanPatel7/Restaurant-Management-System.git
cd Restaurant-Management-System

# 2. Install dependencies
flutter pub get

# 3. Run on your preferred platform
flutter run -d windows
# or: flutter run -d android
# or: flutter run -d chrome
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

> **Security Warning:** These default credentials are strictly for initial setup and testing. **Change all passwords and PINs immediately** (and disable any unused accounts) from **Staff & RBAC (`/accounts`)** before deploying in a live restaurant.

---

## Cloud Hosted Web Menu & Customer QR Flow

1. **Customize Your Restaurant Profile (`/profile`)**:
   - Sign in as **Admin** or **Manager**, set your restaurant name, tagline, contact details, GSTIN, and optionally upload a custom logo.
2. **Manage Menu & Push Live (`/menu` or `/web-menu`)**:
   - Add or update categories, dishes, and prices in **Menu**.
   - Click **Push Live** in the **Menu Live Sync Banner** (or inside **Web Menu & Backups**) to publish the latest menu, tables, pre-booking statuses, and branding directly to Firebase Cloud Firestore.
3. **Generate & Print Table QR Codes (`/qr-studio`)**:
   - Open **QR Studio** to generate table QR links (e.g., `https://plategrid-live-menu-2026.web.app/?table=T01`) and export print-ready PDF sheets.
4. **Diner Self-Ordering & Waiter Scan (`/waiter/verify`)**:
   - Guests scan their table QR code using any smartphone camera (works on mobile data or Wi-Fi), browse the menu, and build a cart to generate their **Order QR (`PGO` v2)**.
   - Waiters tap the centered **Scan QR** button on mobile (or open **Scan & Order**) to scan either the guest's **Order QR** (confirms directly into KDS as a KOT) or a **Table QR** (starts an order or toggles pre-booking).
5. **Deploying `customer_web/` to Your Own Firebase Project** *(optional)*:
   ```bash
   firebase login
   firebase deploy --only hosting,firestore
   ```

---

## Building APK & Windows PC Setup Installer

### Android Release APK

```bash
flutter build apk --release
```

Outputs the release APK at `build/app/outputs/flutter-apk/app-release.apk` (also copyable as `build/installer/Dawatos-v1.3.0.apk`).

### Shareable Windows PC Setup Installer (`Dawatos-Setup.exe`)

The repository includes an automated PowerShell script and Inno Setup 6 configuration:

1. Install **Visual Studio Build Tools 2022** with *Desktop development with C++* and a Windows 10/11 SDK.
2. Install **Inno Setup 6**:
   ```powershell
   winget install JRSoftware.InnoSetup --scope user
   ```
3. Run the build script from the repository root:
   ```powershell
   .\installer\build_setup.ps1
   ```

This compiles the Windows x64 release executable (`build\windows\x64\runner\Release\dawatos.exe`), bundles the MSVC x64 CRT runtime DLLs (`Microsoft.VC143.CRT`) so target PCs do not need Visual Studio Build Tools, and generates a single shareable offline installer at:

```text
build\installer\Dawatos-Setup.exe
```

> Local database files under `<AppData>\plategrid_data\` are **never deleted** during upgrades or uninstalls, keeping restaurant records safe.

---

## Data Storage & Backups

On desktop and mobile platforms, Dawatos stores **9 independent JSON collections** inside `<AppData>\plategrid_data\` using atomic file writes:

| Collection File | Contents |
| :--- | :--- |
| `config.json` | Restaurant profile, custom logo, hosted web menu URL/version, pending sync changes, backup interval |
| `accounts.json` | Staff accounts, salted PIN/password hashes, RBAC permission flags |
| `menu.json` | Menu categories and menu items |
| `tables.json` | Dining tables, floor layout coordinates, and pre-booked reservation metadata |
| `sessions.json` | Active and historical table sessions |
| `kots.json` | Kitchen Order Tickets (KOTs) and split-timing item statuses |
| `bills.json` | Completed, modified, and voided bills |
| `expenses.json` | Recorded restaurant expenses |
| `logs.json` | Audit log entries |

- **Automatic Backups:** Snapshots are created automatically every **30 minutes** by default (`autoBackupIntervalMinutes: 30`), retaining up to **14 snapshots** (`defaultMaxSnapshots`), managed inside **Web Menu & Backups (`/web-menu`)**.
- **Backup Validation & Limits:** Snapshots follow `plategrid_<timestamp>_<reason>.json` naming and enforce a maximum backup size of **25 MB**.
- **Import / Export:** Supports JSON backup restore and CSV/PDF reporting (`csv_json_utils.dart`).

---

## Security Highlights

- **Salted Cryptographic Hashing:** Passwords and PINs are hashed with cryptographically secure random 16-byte salts (`Random.secure()`) via `crypto`.
- **Brute-Force Lockout & Auto-Lock:** Rate-limited sign-in lockout countdown plus 15-minute idle terminal auto-lock.
- **HMAC-SHA256 & Redaction Helpers:** Integrity checks and sensitive-field redaction in `security_utils.dart`.
- **Strict RBAC Route Guards:** Every route in `app_router.dart` enforces role and granular permission checks on navigation and deep links.
- **Firestore Security Rules:** Explicit `firestore.rules` and `firestore.indexes.json` govern live menu read/write access while keeping POS billing, staff credentials, and audit logs strictly local.

---

## Testing

Run the full automated test suite (**174 tests** across 22 files covering branding, intro animation, cloud menu sync, QR scanning, pre-booked tables, restaurant profile, billing, KDS, floor plan, RBAC, theme reveal, security hardening, and full E2E flows):

```bash
flutter test
```

Run targeted suites, for example:

```bash
flutter test test/dawatos_branding_test.dart
flutter test test/dawatos_features_test.dart
flutter test test/cloud_menu_sync_test.dart
flutter test test/billing_test.dart
flutter test test/security_hardening_test.dart
flutter test test/e2e_plategrid_test.dart
```

Run static analysis:

```bash
flutter analyze
```

---

## Roadmap

- Add UI screenshots and an animated intro walkthrough GIF under `docs/screenshots/`.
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
