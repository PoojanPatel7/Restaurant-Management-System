# PlateGrid Local — Design System (`MASTER.md`)

**Theme:** **Apple HIG Dual-Mode** (iOS / iPadOS / macOS Grouped Neutrals + System Accents)  
**Platforms:** Phone (`<600px`), Tablet (`600–1023px`), Laptop (`1024–1439px`), Desktop PC (`>=1440px`), Embedded Customer QR Web App (`customer_web_app.dart`)

---

## 1. Visual & Interaction Direction

- **Visual Thesis:** Calm, effortless, human-crafted hospitality POS modeled on native Apple interfaces (macOS Finder/Settings, iPadOS POS, iOS grouped lists). Light Mode uses `#F2F2F7` grouped neutral canvas with pure `#FFFFFF` cards and whisper-quiet ambient shadows (`black @ 4–8%`). Dark Mode uses true `#000000` canvas with `#141416` chrome, `#1C1C1E` cards, and `#2C2C2E` elevated overlays. Zero neon outer glows, zero dot-grid radial blooms, and zero heavy double-bordered pills.
- **Interaction Thesis:** Snappy `150–260ms` transitions (`Curves.easeOutCubic` / `emphasizedDecelerate`), subtle tactile press detent (`0.97–0.985`) via `PgPressable`, crisp desktop hover elevation, bottom-anchored thumb-zone CTAs on phones, `RepaintBoundary`-isolated per-second KDS timers, and full `PgMotion.reduced(context)` degradation.

---

## 2. Core Design Tokens

| Role | Light Mode | Dark Mode | Purpose |
|---|---|---|---|
| Canvas (`canvas`) | `#F2F2F7` | `#000000` | Grouped app background |
| Recessed Well (`surfaceLowest`) | `#E9E9EF` | `#0D0D0F` | Search bars, inputs, segmented tracks |
| Chrome / Sidebar (`surfaceLow`) | `#F7F7FA` | `#141416` | Sidebar, toolbar, tab bar |
| Card (`surfaceCard`) | `#FFFFFF` | `#1C1C1E` | Content cards, table tiles, rows |
| Elevated (`surfaceElevated`) | `#FFFFFF` | `#2C2C2E` | Dialogs, sheets, popovers |
| Hover / Fill (`surfaceHover`) | `#E5E5EA` | `#3A3A3C` | Controls, disabled fills, neutral pills |
| Hairline (`border`) | `#E5E5EA` | `#2C2C2E` | 1px dividers & subtle borders |
| Strong Border (`borderStrong`) | `#C7C7CC` | `#48484A` | Emphasis outlines |
| Primary Ink (`textPrimary`) | `#1D1D1F` | `#F5F5F7` | Headings & primary copy |
| Secondary Ink (`textSecondary`) | `#6E6E73` | `#A1A1A6` | Supporting labels & metadata |
| Muted Ink (`textMuted`) | `#8E8E93` | `#6E6E73` | Placeholders & inactive icons |
| Primary (System Blue) | `#0071E3` | `#0A84FF` | Primary CTAs, active nav, selection |
| Success (System Green) | `#248A3D` | `#30D158` | Veg, LAN Online, Ready/Served, Dining |
| Switch Active | `#34C759` | `#30D158` | Native iOS-style toggle track |
| Secondary (System Orange) | `#C96A00` | `#FF9F0A` | Seated, Preparing, Warnings, Drafts |
| Info (Indigo / Cyan) | `#5856D6` | `#64D2FF` | Billing, Cashier role, Info toasts |
| Danger (System Red) | `#D70015` | `#FF453A` | Rush/Overdue, Non-Veg, Void/Delete, Offline |
| Toast Banner (`toastSurface`) | `#FFFFFF` | `#2C2C2E` | Native floating notification banners |

---

## 3. Typography, Geometry & Breakpoints

- **UI Font:** `.SF Pro Text` → `SF Pro Text`, `SF Pro Display`, `Segoe UI Variable Text`, `Segoe UI`, `Roboto`, `Helvetica Neue`, `Arial`, `sans-serif`.
- **Mono Font:** `SF Mono` → `Cascadia Mono`, `Consolas`, `Menlo`, `Roboto Mono`, `monospace` with `FontFeature.tabularFigures()`.
- **Spacing:** `4 / 8 / 12 / 16 / 24 / 32` (`AppSpacing.xs..xxl`), min touch target `48dp`, sidebar `248px` / compact rail `72px`.
- **Radii:** Cards `16px`, controls `12px`, dialogs `20px`, bottom sheets `22px`, pills `999px`.
- **Breakpoints (`PgBreakpoints`):**
  - `phone` (`<600px`): iOS Tab Bar + drawer, 1–2 col grids, thumb-zone CTAs.
  - `tablet` (`600–1023px`): collapsible `72px <-> 248px` rail, 2–3 col grids.
  - `laptop` (`1024–1439px`): persistent `248px` grouped sidebar, 3–4 col grids.
  - `wideDesktop` (`>=1440px`): persistent `248px` grouped sidebar, `PgContentContainer` max-width `1440px`.
