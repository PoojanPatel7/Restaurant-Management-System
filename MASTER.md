# PlateGrid Local — Design System (`MASTER.md`)

**Theme:** Theme 04 — **Neon Apricot & Carbon Ink** (Dark-First Cyber-Hospitality POS)  
**Platforms:** Android Mobile (`<600px`), Tablet (`600–1023px`), Laptop (`1024–1439px`), Desktop PC (`>=1440px`), Embedded Customer QR Web App (`customer_web_app.dart`)

---

## 1. Validated Direction Contract

- **Visual Thesis:** High-velocity dark-first hospitality POS anchored on `#0A0F18` Carbon Ink canvas and `#151D2C` elevated slate cards (`1px` `#243044` hairline borders), reserving `#FF5E25` Electric Apricot (`#0A0F18` ink, 6.29:1) for primary CTAs and Live tables, `#00D8B4` Neon Cyan (`#0A0F18` ink, 10.49:1) for Dining and LAN Live Sync, `#7D38FF` Cyber Violet (`#FFFFFF` ink, 5.41:1) for Rush/Overdue alerts, and crisp `#F1F5F9` Light Ash floating toasts (`#0A0F18` ink, 17.52:1), with `Plus Jakarta Sans` + tabular `JetBrains Mono` typography scaling cleanly across phone, tablet, laptop, and desktop PC viewports.
- **Interaction Thesis:** Snappy `140–260ms` transitions (`Curves.easeOutCubic` / `emphasizedDecelerate` enter, faster `140ms` exit), spring press detent (`0.97–0.985`) via `PgPressable`, desktop pointer hover cues (`120ms`), thumb-zone bottom-anchored primary CTAs on phones, `RepaintBoundary`-isolated per-second KDS timers, no layout-property animations, and full `PgMotion.reduced(context)` degradation.
- **Allowed patterns:** Controlled multi-layer `glowShadow(...)` exclusively on Live/Dining/Rush table tiles, overdue/rush KDS headers, primary hover/press CTA, and the active LAN Live Sync dot; tabular monospace figures; `1px` structural hairline borders; ambient live-sync dot pulse (disabled when reduced motion is active).

---

## 2. Core Design Tokens & Diff Summary

### Replaced / Added Tokens (from legacy Warm Ivory & Burnt Saffron)
| Role | Legacy Value | New Theme 04 Token | Hex | Contrast Verified |
|---|---|---|---|---|
| App Canvas (`surface`) | `#F7F5F0` (`warmIvory`) | `carbonInk` | `#0A0F18` | Canvas |
| Recessed Well (`surfaceContainerLowest`) | `#FFFFFF` | `surfaceLowest` | `#070B12` | Input wells |
| Shell Rail / Top Bar (`surfaceContainerLow`) | `#14171F` / `#FFFFFF` | `surfaceLow` | `#0F1623` | Chrome |
| Card / Table Surface (`surfaceContainer`) | `#FFFFFF` / `#1C202B` | `surfaceDefault` | `#151D2C` | Cards |
| Dialog / Sheet (`surfaceContainerHigh`) | `#F1EFE9` / `#242936` | `surfaceHigh` | `#1C2638` | Overlays |
| Active Chip / Track (`surfaceContainerHighest`) | `#E5E7EB` / `#2A3040` | `surfaceHighest` | `#243147` | Controls |
| Hairline Border (`outlineVariant`) | `#E5E7EB` | `hairlineBorder` | `#243044` | 1px borders |
| Focus Border (`outline`) | `#E5E7EB` | `focusBorder` | `#3B4D6B` | Focus rings |
| Primary CTA / Live (`primary`) | `#C2511E` (`burntSaffron`) | `electricApricot` | `#FF5E25` | `#0A0F18` on `#FF5E25` = **6.29:1** |
| Primary Pressed | `#9F3F14` | `electricApricotPressed` | `#D9410C` | `#FFFFFF` = 4.46:1 / `#0A0F18` = 4.71:1 |
| Dining / LAN Sync / Success (`secondary`) | `#0F766E` (`deepTeal`) | `neonCyan` | `#00D8B4` | `#0A0F18` on `#00D8B4` = **10.49:1** |
| Rush / Overdue / VIP (`tertiary`) | `#D97706` (`warmAmber`) | `cyberViolet` | `#7D38FF` | `#FFFFFF` on `#7D38FF` = **5.41:1** |
| Warning Timer | `#D97706` | `amberWarn` | `#FFB020` | `#FFB020` on `#0A0F18` = **10.49:1** |
| Error / Destructive | `#DC2626` | `dangerRed` | `#FF3B5C` | `#FF3B5C` on `#0A0F18` = **5.51:1** |
| Primary Ink (`onSurface`) | `#14171F` | `lightAsh` | `#EBEFF4` | `#EBEFF4` on `#0A0F18` = **16.62:1**, on `#151D2C` = **14.62:1** |
| Secondary Ink (`onSurfaceVariant`) | `#475569` | `mutedAsh` | `#94A3B8` | `#94A3B8` on `#151D2C` = **6.58:1** |
| Floating Toast Pill (`inverseSurface`) | `#FFFFFF` / `#1C202B` | `toastSurface` | `#F1F5F9` | `#0A0F18` on `#F1F5F9` = **17.52:1** |

### Spacing, Radii, Motion & Responsive Scale
- **Spacing:** `4 / 8 / 12 / 16 / 24 / 32` (`AppSpacing.xs..xxl`), min touch target `48dp` on touch devices, `240px` expanded sidebar / `72px` compact rail.
- **Radii:** `14px` cards, `10–12px` controls/buttons, `999px` pills.
- **Responsive Breakpoints (`PgBreakpoints` / `PgScreenTier`):**
  - `phone` (`<600px`): bottom `NavigationBar` + drawer, 1–2 col grids (1 col below `380px` where needed), bottom-sheet CTAs in thumb zone.
  - `tablet` (`600–1023px`): collapsible `72px <-> 240px` rail, 2–3 col grids, adaptive split panes.
  - `laptop` (`1024–1439px`): persistent collapsible `240px` sidebar, `PgContentContainer` max-width `1360px` on list/dashboard views, 3–4 col grids.
  - `wideDesktop` (`>=1440px`): persistent `240px` sidebar, `PgContentContainer` max-width `1440px` (split POS/KDS can use up to `1680px`), 4–5 col grids so cards never over-stretch on 1920px+ monitors.
