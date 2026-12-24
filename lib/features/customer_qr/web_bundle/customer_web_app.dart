import 'dart:convert';

import '../../../core/models/models.dart';
import '../../../core/providers/app_providers.dart';
import 'pure_js_qr.dart';

/// Zero-internet, mobile-first Customer QR Ordering Web App bundle.
///
/// Registers `GET /order/<tableId>` and `GET /order/assets/qr.js` onto
/// [CustomerWebAppRegistry] so [LanHostServer] serves the full customer ordering
/// journey directly over local Wi-Fi with zero CDN dependencies.
abstract final class CustomerWebAppBundle {
  static const String qrAssetPath = 'qr.js';

  /// One-line registration hook invoked during app startup (Phase 4).
  static void register(CustomerWebAppRegistry registry) {
    registry.registerOrderPageBuilder(
      ({
        required TableModel table,
        required RestaurantConfig config,
        required List<MenuCategory> categories,
        required List<MenuItem> items,
        TableSession? activeSession,
        String? wsUrl,
      }) {
        return buildHtmlPage(
          table.id,
          config: config,
          table: table,
          categories: categories,
          items: items,
          activeSession: activeSession,
          wsUrl: wsUrl,
        );
      },
    );
    registry.registerAssetHandler(
      (String subPath, Uri requestUri) => handleAsset(subPath, requestUri),
    );
  }

  /// Serves bundled offline static assets under `/order/assets/<assetPath>`.
  static CustomerWebResponse? handleAsset(
    String assetPath, [
    Uri? requestUri,
  ]) {
    final normalized = assetPath.trim().replaceFirst(RegExp(r'^/+'), '');
    if (normalized == qrAssetPath) {
      return const CustomerWebResponse(
        body: pureJsQrScript,
        contentType: 'application/javascript; charset=utf-8',
        headers: {'Cache-Control': 'public, max-age=3600'},
      );
    }
    return null;
  }

  /// Renders the complete offline HTML/CSS/JS Customer QR Ordering Web App.
  ///
  /// When [inlineQrScript] is `false` (default), loads the pure-JS QR engine
  /// from same-origin `/order/assets/qr.js`. Set `inlineQrScript: true` when
  /// rendering standalone HTML without an asset handler.
  static String buildHtmlPage(
    String tableId, {
    required RestaurantConfig config,
    TableModel? table,
    List<MenuCategory> categories = const [],
    List<MenuItem> items = const [],
    TableSession? activeSession,
    String? wsUrl,
    String? tableSig,
    bool inlineQrScript = false,
  }) {
    final resolvedTable = table ??
        TableModel(
          id: tableId,
          code: tableId.toUpperCase(),
          name: 'Table ${tableId.toUpperCase()}',
          zone: 'Main Hall',
          updatedAt: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        );

    final bootstrap = <String, dynamic>{
      'restaurant': {
        'name': config.name,
        'address': config.address,
        'phone': config.phone,
        'gstin': config.gstin,
        'currencySymbol': config.currencySymbol,
        'gstEnabledByDefault': config.gstEnabledByDefault,
        'defaultGstPercent': config.defaultGstPercent,
        'enableCustomerSelfOrder': config.enableCustomerSelfOrder,
        'wifiSsid': config.wifiSsid,
        'billFooterNote': config.billFooterNote,
      },
      'table': {
        'id': resolvedTable.id,
        'code': resolvedTable.code,
        'name': resolvedTable.name,
        'zone': resolvedTable.zone,
        'capacity': resolvedTable.capacity,
        'status': resolvedTable.status.wireValue,
        'qrHeadline': resolvedTable.qrHeadline,
        'qrWifiNote': resolvedTable.qrWifiNote,
      },
      'categories': categories.map((c) => c.toJson()).toList(),
      'items': items.map((i) => i.toJson()).toList(),
      'activeSession': activeSession == null
          ? null
          : {
              'sessionId': activeSession.sessionId,
              'status': activeSession.status.wireValue,
              'kotCount': activeSession.kotIds.length,
              'createdAt': activeSession.createdAt.toIso8601String(),
            },
      'wsPath': '/ws',
      if (tableSig != null && tableSig.trim().isNotEmpty)
        'tableSig': tableSig.trim(),
    };

    final safeBootstrapJson = _escapeJsonForScript(bootstrap);
    final safeTitle = _escapeHtml('${config.name} · Table ${resolvedTable.code}');
    final safeCafeName = _escapeHtml(config.name);
    final safeTableCode = _escapeHtml(resolvedTable.code);
    final safeZone = _escapeHtml(resolvedTable.zone);
    final qrScriptTag = inlineQrScript
        ? '<script>${pureJsQrScript.replaceAll('</script', r'<\/script')}</script>'
        : '<script src="/order/assets/$qrAssetPath"></script>';

    return '''<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
<meta name="referrer" content="no-referrer">
<meta name="theme-color" content="#000000" id="pgThemeColorMeta">
<title>$safeTitle — PlateGrid Local</title>
<script>(function(){try{var t=window.localStorage.getItem('pg_customer_theme');if(t==='light'||t==='dark'){document.documentElement.setAttribute('data-theme',t);}else if(window.matchMedia&&window.matchMedia('(prefers-color-scheme: light)').matches){document.documentElement.setAttribute('data-theme','light');}else{document.documentElement.setAttribute('data-theme','dark');}}catch(_){document.documentElement.setAttribute('data-theme','dark');}})();</script>
<style>
  :root {
    color-scheme: dark light;
    --bg-canvas: #000000;
    --bg-surface: #1C1C1E;
    --bg-elevated: #2C2C2E;
    --bg-lowest: #0D0D0F;
    --bg-low: #141416;
    --border-subtle: #2C2C2E;
    --border-focus: #48484A;
    --accent-primary: #0A84FF;
    --accent-primary-press: #409CFF;
    --accent-primary-ink: #FFFFFF;
    --accent-primary-tint: rgba(10, 132, 255, 0.16);
    --accent-primary-border: rgba(10, 132, 255, 0.44);
    --accent-primary-glow: rgba(10, 132, 255, 0.22);
    --accent-success: #30D158;
    --accent-secondary: #FF9F0A;
    --accent-secondary-ink: #1C1C1E;
    --accent-secondary-tint: rgba(255, 159, 10, 0.16);
    --accent-secondary-border: rgba(255, 159, 10, 0.42);
    --accent-info: #64D2FF;
    --accent-info-tint: rgba(100, 210, 255, 0.16);
    --accent-info-border: rgba(100, 210, 255, 0.42);
    --danger-red: #FF453A;
    --danger-tint: rgba(255, 69, 58, 0.16);
    --danger-border: rgba(255, 69, 58, 0.42);
    --text-primary: #F5F5F7;
    --text-muted: #A1A1A6;
    --text-subtle: #6E6E73;
    --toast-bg: #2C2C2E;
    --toast-ink: #F5F5F7;
    --topbar-bg: rgba(20, 20, 22, 0.82);
    --sticky-fade: linear-gradient(to top, rgba(0, 0, 0, 0.96) 65%, rgba(0, 0, 0, 0));
    --banner-danger-ink: #FFD1CE;
    --r-card: 16px;
    --r-ctrl: 12px;
    --r-pill: 999px;
    --font-ui: -apple-system, BlinkMacSystemFont, 'SF Pro Text', 'Segoe UI Variable', 'Segoe UI', Roboto, Arial, sans-serif;
    --font-mono: 'SF Mono', ui-monospace, 'Cascadia Mono', Consolas, Menlo, monospace;
    --ease-spring: cubic-bezier(0.22, 1, 0.36, 1);
    --ease-standard: cubic-bezier(0.2, 0, 0, 1);
  }
  :root[data-theme="light"] {
    --bg-canvas: #F2F2F7;
    --bg-surface: #FFFFFF;
    --bg-elevated: #F7F7FA;
    --bg-lowest: #E9E9EF;
    --bg-low: #F7F7FA;
    --border-subtle: #E5E5EA;
    --border-focus: #C7C7CC;
    --accent-primary: #0071E3;
    --accent-primary-press: #005BBF;
    --accent-primary-ink: #FFFFFF;
    --accent-primary-tint: rgba(0, 113, 227, 0.11);
    --accent-primary-border: rgba(0, 113, 227, 0.38);
    --accent-primary-glow: rgba(0, 113, 227, 0.16);
    --accent-success: #248A3D;
    --accent-secondary: #C96A00;
    --accent-secondary-ink: #FFFFFF;
    --accent-secondary-tint: rgba(201, 106, 0, 0.12);
    --accent-secondary-border: rgba(201, 106, 0, 0.38);
    --accent-info: #5856D6;
    --accent-info-tint: rgba(88, 86, 214, 0.12);
    --accent-info-border: rgba(88, 86, 214, 0.38);
    --danger-red: #D70015;
    --danger-tint: rgba(215, 0, 21, 0.10);
    --danger-border: rgba(215, 0, 21, 0.36);
    --text-primary: #1D1D1F;
    --text-muted: #6E6E73;
    --text-subtle: #8E8E93;
    --toast-bg: #FFFFFF;
    --toast-ink: #1D1D1F;
    --topbar-bg: rgba(247, 247, 250, 0.84);
    --sticky-fade: linear-gradient(to top, rgba(242, 242, 247, 0.96) 65%, rgba(242, 242, 247, 0));
    --banner-danger-ink: #8A000D;
  }

  /* Native View Transitions API Circular Theme Reveal */
  ::view-transition-old(root),
  ::view-transition-new(root) {
    animation: none;
    mix-blend-mode: normal;
  }
  ::view-transition-old(root) {
    z-index: 1;
  }
  ::view-transition-new(root) {
    z-index: 2147483646;
  }
  .pg-theme-wave-ring {
    position: fixed;
    left: 0;
    top: 0;
    border-radius: 999px;
    pointer-events: none;
    z-index: 2147483647;
    border: 2.5px solid var(--accent-primary);
    box-shadow:
      0 10px 28px rgba(0, 0, 0, 0.35),
      0 0 24px var(--accent-primary-glow),
      inset 0 0 16px var(--accent-secondary-tint);
    transform: translate(-50%, -50%) scale(0);
    opacity: 0;
    will-change: transform, opacity;
  }

  * { box-sizing: border-box; -webkit-tap-highlight-color: transparent; }
  html, body {
    margin: 0; padding: 0;
    background: var(--bg-canvas); color: var(--text-primary);
    font-family: var(--font-ui); font-size: 14px; line-height: 1.45;
    overflow-x: hidden;
  }
  body { min-height: 100dvh; padding-bottom: calc(108px + env(safe-area-inset-bottom, 0px)); }
  button, input, textarea { font-family: inherit; }
  button { cursor: pointer; }
  .mono { font-family: var(--font-mono); font-variant-numeric: tabular-nums; }
  .hidden { display: none !important; }

  .shell { max-width: 1120px; margin: 0 auto; min-height: 100dvh; display: flex; flex-direction: column; width: 100%; }

  /* Header */
  .topbar {
    position: sticky; top: 0; z-index: 30;
    background: var(--topbar-bg); color: var(--text-primary);
    backdrop-filter: blur(12px);
    padding: 12px 16px;
    border-bottom: 1px solid var(--border-subtle);
  }
  .topbar-inner { max-width: 1120px; margin: 0 auto; display: flex; align-items: center; justify-content: space-between; gap: 12px; }
  .brand-row { display: flex; align-items: center; gap: 10px; min-width: 0; flex: 1; }
  .brand-mark {
    width: 36px; height: 36px; border-radius: var(--r-ctrl);
    background: var(--accent-primary); color: var(--accent-primary-ink);
    box-shadow: 0 0 16px var(--accent-primary-glow);
    display: flex; align-items: center; justify-content: center; flex-shrink: 0;
  }
  .cafe-title { margin: 0; font-size: 16px; font-weight: 700; color: var(--text-primary); white-space: nowrap; overflow: hidden; text-overflow: ellipsis; letter-spacing: -0.2px; }
  .cafe-sub { margin: 1px 0 0; font-size: 12px; color: var(--text-muted); display: flex; align-items: center; gap: 6px; min-width: 0; }
  .topbar-actions { display: flex; align-items: center; gap: 8px; flex-shrink: 0; }
  .theme-toggle-btn {
    width: 40px; height: 40px; min-width: 40px; min-height: 40px;
    border-radius: var(--r-pill);
    border: 1px solid var(--border-subtle);
    background: var(--bg-surface);
    color: var(--accent-secondary);
    display: inline-flex; align-items: center; justify-content: center;
    flex-shrink: 0;
    transition: background .15s var(--ease-standard), border-color .15s var(--ease-standard), transform .14s var(--ease-spring);
  }
  .theme-toggle-btn:hover { background: var(--bg-elevated); border-color: var(--border-focus); }
  .theme-toggle-btn:active { transform: scale(0.95); }
  :root[data-theme="light"] .theme-toggle-btn { color: var(--accent-primary); }
  .table-pill {
    display: inline-flex; align-items: center; gap: 6px;
    background: var(--bg-surface); border: 1px solid var(--border-subtle);
    color: var(--text-primary); border-radius: var(--r-pill);
    padding: 6px 12px; font-size: 12px; font-weight: 700; flex-shrink: 0;
  }
  .status-dot { width: 8px; height: 8px; border-radius: var(--r-pill); background: var(--accent-primary); box-shadow: 0 0 8px var(--accent-primary-glow); display: inline-block; }
  .status-dot.amber { background: var(--accent-secondary); box-shadow: 0 0 8px var(--accent-secondary-tint); animation: pulse 1.6s infinite; }
  .status-dot.crimson { background: var(--danger-red); box-shadow: 0 0 8px var(--danger-tint); }
  @keyframes pulse { 0%,100% { opacity: 1; } 50% { opacity: 0.4; } }

  /* Offline / Error Banner */
  .net-banner {
    background: var(--danger-tint); border-bottom: 1px solid var(--danger-border);
    color: var(--banner-danger-ink); padding: 10px 16px;
    display: flex; align-items: center; justify-content: space-between; gap: 10px; font-size: 13px; font-weight: 600;
  }
  .net-banner .left { display: flex; align-items: center; gap: 8px; min-width: 0; }
  .net-retry {
    min-height: 48px; min-width: 48px; padding: 10px 14px; border-radius: var(--r-ctrl);
    background: var(--danger-red); color: #FFFFFF; border: none; font-size: 13px; font-weight: 700; flex-shrink: 0;
    display: inline-flex; align-items: center; justify-content: center; gap: 6px;
  }
  .net-retry:disabled { opacity: 0.6; cursor: not-allowed; }

  /* Mode Strip (for verified add-on browse) */
  .mode-strip {
    background: var(--accent-primary-tint); border-bottom: 1px solid var(--accent-primary-border);
    color: var(--accent-primary); padding: 10px 16px;
    display: flex; align-items: center; justify-content: space-between; gap: 10px; font-size: 13px; font-weight: 600;
  }
  .mode-strip button {
    min-height: 48px; padding: 10px 14px; border-radius: var(--r-pill);
    border: 1px solid var(--accent-primary-border); background: var(--bg-surface); color: var(--accent-primary); font-size: 12.5px; font-weight: 700; flex-shrink: 0;
  }

  /* Content */
  .page { padding: 14px; display: flex; flex-direction: column; gap: 14px; width: 100%; }
  @media (min-width: 600px) { .page { padding: 20px; gap: 16px; } }
  @media (min-width: 1024px) { .page { padding: 24px; gap: 18px; } }

  .card {
    background: var(--bg-surface); border: 1px solid var(--border-subtle);
    border-radius: var(--r-card); padding: 16px;
  }
  .card-dark {
    background: var(--bg-lowest); border: 1px solid var(--border-subtle);
    color: var(--text-primary); border-radius: var(--r-card); padding: 20px;
  }

  /* Search & Filter Toolbar */
  .search-wrap { position: relative; }
  .search-wrap svg { position: absolute; left: 14px; top: 50%; transform: translateY(-50%); color: var(--text-muted); pointer-events: none; }
  .search-input {
    width: 100%; min-height: 48px; padding: 12px 48px 12px 42px;
    background: var(--bg-lowest); border: 1px solid var(--border-subtle);
    border-radius: var(--r-ctrl); font-size: 14px; color: var(--text-primary); outline: none;
    transition: border-color .15s var(--ease-standard), box-shadow .15s var(--ease-standard);
  }
  .search-input::placeholder { color: var(--text-subtle); }
  .search-input:focus { border-color: var(--accent-primary); box-shadow: 0 0 0 3px var(--accent-primary-tint); }
  .search-clear {
    position: absolute; right: 0; top: 50%; transform: translateY(-50%);
    width: 48px; height: 48px; border: none; background: transparent; color: var(--text-muted);
    display: flex; align-items: center; justify-content: center; border-radius: var(--r-pill);
  }

  .chip-row { display: flex; gap: 8px; overflow-x: auto; padding-bottom: 2px; scrollbar-width: none; }
  .chip-row::-webkit-scrollbar { display: none; }
  .pill {
    min-height: 48px; padding: 10px 16px; border-radius: var(--r-pill);
    border: 1px solid var(--border-subtle); background: var(--bg-surface); color: var(--text-muted);
    font-size: 13px; font-weight: 600; white-space: nowrap; display: inline-flex; align-items: center; gap: 6px;
    flex-shrink: 0;
    transition: background .16s var(--ease-standard), color .16s var(--ease-standard), border-color .16s var(--ease-standard), transform .16s var(--ease-spring);
  }
  .pill:active { transform: scale(0.97); }
  .pill.active { background: var(--bg-elevated); color: var(--text-primary); border-color: var(--border-focus); }
  .pill.cat.active { background: var(--accent-primary); color: var(--accent-primary-ink); border-color: var(--accent-primary); font-weight: 700; }
  .pill.veg.active { background: var(--accent-primary); color: var(--accent-primary-ink); border-color: var(--accent-primary); font-weight: 700; }
  .pill.nonveg.active { background: var(--danger-red); color: #FFFFFF; border-color: var(--danger-red); font-weight: 700; }
  .pill.egg.active { background: var(--accent-secondary); color: var(--accent-secondary-ink); border-color: var(--accent-secondary); font-weight: 700; }

  /* FSSAI Dietary Mark */
  .diet {
    width: 15px; height: 15px; border-radius: 3px; border: 1.5px solid var(--accent-primary);
    display: inline-flex; align-items: center; justify-content: center; flex-shrink: 0;
  }
  .diet::after { content: ''; width: 7px; height: 7px; border-radius: 999px; background: var(--accent-primary); }
  .diet.nonVeg { border-color: var(--danger-red); }
  .diet.nonVeg::after { background: var(--danger-red); }
  .diet.egg { border-color: var(--accent-secondary); }
  .diet.egg::after { background: var(--accent-secondary); }

  /* Menu Grid */
  .menu-section-title { margin: 8px 2px 4px; font-size: 12px; font-weight: 700; color: var(--text-muted); text-transform: uppercase; letter-spacing: 0.7px; }
  .menu-grid { display: grid; grid-template-columns: 1fr; gap: 12px; }
  @media (min-width: 600px) {
    .menu-grid { grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 14px; }
  }
  @media (min-width: 1024px) {
    .menu-grid { grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 16px; }
  }

  .dish-card {
    background: var(--bg-surface); border: 1px solid var(--border-subtle);
    border-radius: var(--r-card); padding: 14px;
    display: flex; flex-direction: column; justify-content: space-between; gap: 12px;
    min-width: 0;
    transition: transform .18s var(--ease-spring), border-color .16s var(--ease-standard), box-shadow .18s var(--ease-standard);
  }
  @media (hover: hover) {
    .dish-card:not(.soldout):hover {
      border-color: var(--accent-primary-border);
      box-shadow: 0 8px 22px rgba(0, 0, 0, 0.16), 0 0 16px var(--accent-primary-glow);
    }
  }
  .dish-card.soldout { opacity: 0.56; background: var(--bg-lowest); }
  .dish-head { display: flex; align-items: flex-start; justify-content: space-between; gap: 8px; }
  .dish-meta { display: flex; align-items: center; gap: 6px; flex-wrap: wrap; margin-bottom: 6px; }
  .badge {
    display: inline-flex; align-items: center; gap: 4px;
    padding: 3px 9px; border-radius: var(--r-pill);
    font-size: 11px; font-weight: 700; letter-spacing: 0.2px;
    background: var(--bg-elevated); color: var(--text-muted); border: 1px solid var(--border-subtle);
  }
  .badge.brand { background: var(--accent-primary-tint); color: var(--accent-primary); border-color: var(--accent-primary-border); }
  .badge.teal { background: var(--accent-primary-tint); color: var(--accent-primary); border-color: var(--accent-primary-border); }
  .badge.amber { background: var(--accent-secondary-tint); color: var(--accent-secondary); border-color: var(--accent-secondary-border); }
  .badge.crimson { background: var(--danger-tint); color: var(--danger-red); border-color: var(--danger-border); }
  .badge.info { background: var(--accent-info-tint); color: var(--accent-info); border-color: var(--accent-info-border); }
  .dish-name { margin: 0; font-size: 15px; font-weight: 700; color: var(--text-primary); overflow-wrap: anywhere; }
  .dish-desc { margin: 4px 0 0; font-size: 12.5px; color: var(--text-muted); display: -webkit-box; -webkit-line-clamp: 2; -webkit-box-orient: vertical; overflow: hidden; }
  .dish-foot { display: flex; align-items: center; justify-content: space-between; gap: 10px; flex-wrap: wrap; }
  .dish-price { font-size: 16px; font-weight: 700; color: var(--text-primary); font-variant-numeric: tabular-nums; }
  .dish-prep { font-size: 11.5px; color: var(--text-muted); display: flex; align-items: center; gap: 4px; margin-top: 2px; font-variant-numeric: tabular-nums; }

  /* Buttons & Processing Spinner */
  .pg-spin {
    width: 15px; height: 15px; border-radius: 999px;
    border: 2px solid currentColor; border-right-color: transparent;
    display: inline-block; animation: pgSpin .65s linear infinite; flex-shrink: 0;
  }
  @keyframes pgSpin { to { transform: rotate(360deg); } }
  .btn {
    min-height: 48px; padding: 10px 18px; border-radius: var(--r-ctrl);
    border: 1px solid transparent; font-size: 14px; font-weight: 700;
    display: inline-flex; align-items: center; justify-content: center; gap: 8px;
    transition: background .15s var(--ease-standard), border-color .15s var(--ease-standard), box-shadow .16s var(--ease-standard), transform .16s var(--ease-spring);
  }
  .btn:active, .btn-add:active, .stepper button:active, .icon-btn:active, .cart-bar-btn:active { transform: scale(0.975); }
  .btn-primary { background: var(--accent-primary); color: var(--accent-primary-ink); }
  .btn-primary:hover { background: var(--accent-primary-press); box-shadow: 0 6px 20px var(--accent-primary-glow); }
  .btn-teal { background: var(--accent-primary); color: var(--accent-primary-ink); }
  .btn-outline { background: var(--bg-surface); color: var(--text-primary); border-color: var(--border-subtle); }
  .btn-outline:hover { background: var(--bg-elevated); border-color: var(--border-focus); }
  .btn-ghost { background: transparent; color: var(--text-muted); }
  .btn-ghost:hover { color: var(--text-primary); background: var(--bg-elevated); }
  .btn-danger-outline { background: var(--bg-surface); color: var(--danger-red); border-color: var(--danger-border); }
  .btn-block { width: 100%; }
  .btn:disabled, .icon-btn:disabled { opacity: 0.6; cursor: not-allowed; }
  .btn-add {
    min-height: 48px; min-width: 96px; padding: 8px 16px;
    border-radius: var(--r-ctrl); border: 1.5px solid var(--accent-primary);
    background: var(--accent-primary-tint); color: var(--accent-primary);
    font-size: 13.5px; font-weight: 700; display: inline-flex; align-items: center; justify-content: center; gap: 6px;
    transition: background .15s var(--ease-standard), transform .16s var(--ease-spring);
  }
  .btn-add:hover { background: var(--accent-primary-glow); }
  .stepper {
    display: inline-flex; align-items: center; border-radius: var(--r-ctrl);
    background: var(--bg-elevated); border: 1px solid var(--border-subtle);
    color: var(--text-primary); overflow: hidden; height: 48px; flex-shrink: 0;
  }
  .stepper button {
    width: 48px; height: 48px; border: none; background: transparent; color: var(--text-primary);
    display: flex; align-items: center; justify-content: center;
    transition: background .12s var(--ease-standard), transform .14s var(--ease-spring);
  }
  .stepper button:hover { background: var(--accent-primary-tint); }
  .stepper span { min-width: 26px; text-align: center; font-weight: 700; font-size: 14px; font-variant-numeric: tabular-nums; }

  /* Sticky Bottom Cart Bar */
  .cart-bar {
    position: fixed; left: 0; right: 0; bottom: 0; z-index: 40;
    padding: 12px 16px calc(12px + env(safe-area-inset-bottom, 0px));
    background: var(--sticky-fade);
    pointer-events: none;
  }
  .cart-bar-btn {
    pointer-events: auto; max-width: 560px; margin: 0 auto; width: 100%;
    min-height: 58px; padding: 12px 18px;
    background: var(--accent-primary); color: var(--accent-primary-ink);
    border: none; border-radius: var(--r-card);
    display: flex; align-items: center; justify-content: space-between; gap: 12px;
    box-shadow: 0 10px 26px rgba(0, 0, 0, 0.24), 0 0 22px var(--accent-primary-glow);
    font-size: 14px; font-weight: 800;
    transition: transform .16s var(--ease-spring), background .15s var(--ease-standard), box-shadow .16s var(--ease-standard);
  }
  .cart-bar.pop-in .cart-bar-btn { animation: pgCartPopIn .26s var(--ease-spring) both; }
  .cart-bar-btn.teal {
    background: var(--accent-primary); color: var(--accent-primary-ink);
    box-shadow: 0 10px 26px rgba(0, 0, 0, 0.24), 0 0 22px var(--accent-primary-glow);
  }
  .cart-count-pill {
    display: inline-flex; align-items: center; justify-content: center;
    min-width: 28px; height: 28px; padding: 0 8px;
    background: rgba(6, 26, 21, 0.16); color: var(--accent-primary-ink);
    border-radius: var(--r-pill); font-size: 13px; font-weight: 800;
    font-variant-numeric: tabular-nums;
  }
  .cart-count-pill.bump { animation: pgQtyBump .24s var(--ease-spring); }
  @keyframes pgCartPopIn { from { opacity: 0; transform: translateY(18px) scale(0.97); } to { opacity: 1; transform: translateY(0) scale(1); } }
  @keyframes pgQtyBump { 0% { transform: scale(1); } 45% { transform: scale(1.24); } 100% { transform: scale(1); } }

  /* Cart / Review View */
  .view-header { display: flex; align-items: center; justify-content: space-between; gap: 10px; }
  .view-title { margin: 0; font-size: 20px; font-weight: 700; letter-spacing: -0.3px; color: var(--text-primary); }
  .cart-item { display: flex; align-items: flex-start; justify-content: space-between; gap: 12px; padding: 12px 0; border-bottom: 1px solid var(--border-subtle); }
  .cart-item:last-child { border-bottom: none; padding-bottom: 0; }
  .cart-item-sub { font-size: 12px; color: var(--text-muted); margin-top: 2px; }
  .cart-item-note { font-size: 12px; color: var(--accent-secondary); background: var(--accent-secondary-tint); border: 1px solid var(--accent-secondary-border); padding: 3px 8px; border-radius: 6px; display: inline-block; margin-top: 5px; }
  .summary-row { display: flex; justify-content: space-between; align-items: center; padding: 6px 0; font-size: 14px; color: var(--text-muted); font-variant-numeric: tabular-nums; }
  .summary-row.total { border-top: 1px solid var(--border-subtle); margin-top: 6px; padding-top: 12px; font-size: 17px; font-weight: 700; color: var(--text-primary); }
  .note-input {
    width: 100%; min-height: 48px; padding: 12px 14px;
    border: 1px solid var(--border-subtle); border-radius: var(--r-ctrl);
    font-size: 14px; color: var(--text-primary); background: var(--bg-lowest); resize: vertical; outline: none;
  }
  .note-input::placeholder { color: var(--text-subtle); }
  .note-input:focus { border-color: var(--accent-primary); box-shadow: 0 0 0 3px var(--accent-primary-tint); }

  /* Status Banners */
  .banner {
    border-radius: var(--r-card); padding: 14px 16px;
    display: flex; align-items: flex-start; gap: 12px; border: 1px solid transparent;
  }
  .banner.amber { background: var(--accent-secondary-tint); border-color: var(--accent-secondary-border); color: var(--text-primary); }
  .banner.teal { background: var(--accent-primary-tint); border-color: var(--accent-primary-border); color: var(--text-primary); }
  .banner.crimson { background: var(--danger-tint); border-color: var(--danger-border); color: var(--banner-danger-ink); }
  .banner-title { margin: 0; font-size: 15px; font-weight: 700; color: var(--text-primary); }
  .banner-sub { margin: 2px 0 0; font-size: 12.5px; color: var(--text-muted); }

  /* QR Display */
  .qr-stage {
    background: var(--bg-surface); border: 1px solid var(--border-subtle);
    border-radius: var(--r-card); padding: 20px; text-align: center;
    display: flex; flex-direction: column; align-items: center; gap: 14px;
  }
  .qr-box {
    background: #FFFFFF; border: 2px solid var(--accent-primary);
    box-shadow: 0 0 24px var(--accent-primary-glow);
    border-radius: var(--r-card); padding: 12px; display: inline-flex;
    align-items: center; justify-content: center;
    max-width: 100%;
  }
  .qr-box svg { display: block; width: min(260px, 72vw); height: min(260px, 72vw); }
  .session-code-box {
    background: var(--bg-lowest); color: var(--accent-primary);
    border: 1px solid var(--border-subtle);
    padding: 10px 18px; border-radius: var(--r-ctrl);
    font-size: 18px; font-weight: 700; letter-spacing: 0.8px;
    font-variant-numeric: tabular-nums;
  }

  /* KOT Tracker Cards */
  .kot-card {
    background: var(--bg-surface); border: 1px solid var(--border-subtle);
    border-radius: var(--r-card); overflow: hidden;
  }
  .kot-head {
    padding: 12px 14px; background: var(--bg-low);
    border-bottom: 1px solid var(--border-subtle);
    display: flex; align-items: center; justify-content: space-between; gap: 8px; flex-wrap: wrap;
  }
  .kot-body { padding: 12px 14px; display: flex; flex-direction: column; gap: 8px; }
  .kot-line { display: flex; align-items: center; justify-content: space-between; gap: 10px; font-size: 13.5px; color: var(--text-primary); }
  .kot-line-left { display: flex; align-items: center; gap: 8px; min-width: 0; }
  .kot-qty { font-weight: 700; color: var(--accent-secondary); min-width: 24px; font-variant-numeric: tabular-nums; }

  /* Progress Steps (Agave Teal live tracker) */
  .progress-wrap { margin-top: 10px; }
  .progress-bar { display: flex; gap: 6px; align-items: center; }
  .progress-seg {
    flex: 1; height: 6px; border-radius: var(--r-pill); background: var(--bg-elevated);
    border: 1px solid var(--border-subtle);
    transition: background .28s var(--ease-spring), border-color .2s ease, opacity .2s ease;
  }
  .progress-seg.done { background: var(--accent-primary); border-color: var(--accent-primary); }
  .progress-seg.active {
    background: var(--accent-primary); border-color: var(--accent-primary);
    box-shadow: 0 0 10px var(--accent-primary-glow);
    animation: pgSegPulse 1.6s ease-in-out infinite;
  }
  .progress-labels { display: grid; grid-template-columns: repeat(4, minmax(0, 1fr)); gap: 6px; margin-top: 6px; }
  .progress-step-label {
    font-size: 10.5px; font-weight: 600; color: var(--text-muted); text-align: center;
    white-space: nowrap; overflow: hidden; text-overflow: ellipsis;
    display: inline-flex; align-items: center; justify-content: center; gap: 4px;
  }
  .progress-node {
    width: 6px; height: 6px; border-radius: 999px; background: var(--border-focus); flex-shrink: 0;
  }
  .progress-step-label.done { color: var(--accent-primary); font-weight: 700; }
  .progress-step-label.done .progress-node { background: var(--accent-primary); }
  .progress-step-label.active { color: var(--accent-primary); font-weight: 700; }
  .progress-step-label.active .progress-node { background: var(--accent-primary); box-shadow: 0 0 8px var(--accent-primary-glow); }
  @keyframes pgSegPulse { 0%, 100% { opacity: 1; } 50% { opacity: 0.55; } }

  /* Modal / Bottom Sheet */
  .overlay {
    position: fixed; inset: 0; z-index: 60;
    background: rgba(10, 18, 14, 0.72); backdrop-filter: blur(4px);
    display: flex; align-items: flex-end; justify-content: center;
    animation: pgFadeIn .18s var(--ease-standard);
  }
  @media (min-width: 600px) {
    .overlay { align-items: center; padding: 24px; }
  }
  .sheet {
    width: 100%; max-width: 520px; max-height: 90dvh; overflow-y: auto;
    background: var(--bg-elevated); color: var(--text-primary);
    border-radius: 20px 20px 0 0;
    padding: 18px 18px calc(20px + env(safe-area-inset-bottom, 0px));
    border: 1px solid var(--border-subtle);
    animation: pgSheetUp .26s var(--ease-spring);
  }
  @media (min-width: 600px) {
    .sheet { border-radius: var(--r-card); animation: pgDialogScale .22s var(--ease-spring); }
  }
  @keyframes pgFadeIn { from { opacity: 0; } to { opacity: 1; } }
  @keyframes pgSheetUp { from { opacity: 0; transform: translateY(28px); } to { opacity: 1; transform: translateY(0); } }
  @keyframes pgDialogScale { from { opacity: 0; transform: scale(0.95); } to { opacity: 1; transform: scale(1); } }
  .sheet-head { display: flex; align-items: flex-start; justify-content: space-between; gap: 12px; margin-bottom: 12px; }
  .icon-btn {
    width: 48px; height: 48px; border-radius: var(--r-ctrl);
    border: 1px solid var(--border-subtle); background: var(--bg-surface); color: var(--text-primary);
    display: inline-flex; align-items: center; justify-content: center; flex-shrink: 0;
    transition: background .15s var(--ease-standard), transform .14s var(--ease-spring);
  }
  .option-group { margin: 14px 0; }
  .option-label { font-size: 11.5px; font-weight: 700; color: var(--text-muted); text-transform: uppercase; letter-spacing: 0.6px; margin-bottom: 8px; }
  .option-row {
    min-height: 48px; display: flex; align-items: center; justify-content: space-between; gap: 10px;
    padding: 10px 12px; border: 1px solid var(--border-subtle); border-radius: var(--r-ctrl);
    margin-bottom: 8px; background: var(--bg-surface); color: var(--text-primary); cursor: pointer;
    transition: border-color .15s var(--ease-standard), background .15s var(--ease-standard);
  }
  .option-row.selected { border-color: var(--accent-primary); background: var(--accent-primary-tint); }
  .option-row input { width: 18px; height: 18px; accent-color: var(--accent-primary); }

  /* Floating Toast Stack */
  .toast-stack {
    position: fixed; top: 72px; left: 50%; transform: translateX(-50%); z-index: 80;
    width: min(400px, calc(100vw - 24px));
    display: flex; flex-direction: column; gap: 8px;
    pointer-events: none;
  }
  @media (min-width: 720px) {
    .toast-stack { left: auto; right: 20px; transform: none; width: 372px; }
  }
  .toast-item {
    pointer-events: auto; position: relative; overflow: hidden;
    background: var(--toast-bg); color: var(--toast-ink);
    border: 1px solid var(--border-subtle);
    border-radius: var(--r-card);
    padding: 11px 14px 13px;
    display: flex; align-items: center; gap: 10px;
    box-shadow: 0 14px 32px rgba(0, 0, 0, 0.36);
    animation: pgToastIn .24s var(--ease-spring);
    touch-action: pan-y; user-select: none; cursor: pointer;
  }
  .toast-item.toast-leaving { opacity: 0; transform: translateY(-8px) scale(0.97); transition: opacity .16s ease, transform .16s ease; }
  .toast-item.toast-error { border-color: var(--danger-border); animation: pgToastShake .32s var(--ease-spring); }
  .toast-item.toast-success { border-color: var(--accent-primary-border); }
  .toast-item.toast-warning { border-color: var(--accent-secondary-border); }
  .toast-icon {
    width: 26px; height: 26px; border-radius: var(--r-pill);
    display: inline-flex; align-items: center; justify-content: center; flex-shrink: 0;
  }
  .toast-success .toast-icon { background: rgba(0, 135, 113, 0.16); color: #008771; }
  .toast-error .toast-icon { background: rgba(200, 30, 58, 0.15); color: #C81E3A; }
  .toast-warning .toast-icon { background: rgba(182, 133, 36, 0.18); color: #B68524; }
  .toast-info .toast-icon { background: rgba(27, 107, 147, 0.16); color: #1B6B93; }
  .toast-check-path { stroke-dasharray: 24; stroke-dashoffset: 24; animation: pgDrawCheck .32s .05s var(--ease-spring) forwards; }
  .toast-msg { flex: 1; font-size: 13px; font-weight: 700; line-height: 1.35; color: var(--toast-ink); }
  .toast-count {
    font-family: var(--font-mono); font-variant-numeric: tabular-nums; font-size: 11px; font-weight: 700;
    padding: 2px 7px; border-radius: var(--r-pill);
    background: rgba(10, 18, 14, 0.10); color: var(--toast-ink);
  }
  :root[data-theme="light"] .toast-count { background: rgba(246, 249, 246, 0.16); }
  .toast-progress {
    position: absolute; left: 0; right: 0; bottom: 0; height: 2.5px;
    background: rgba(10, 18, 14, 0.14); transform-origin: left;
  }
  .toast-success .toast-progress { background: var(--accent-primary); }
  .toast-error .toast-progress { background: var(--danger-red); }
  .toast-warning .toast-progress { background: var(--accent-secondary); }
  .toast-info .toast-progress { background: var(--accent-info); }
  @keyframes pgToastIn { from { opacity: 0; transform: translateY(-10px) scale(0.96); } to { opacity: 1; transform: translateY(0) scale(1); } }
  @keyframes pgToastShake {
    0%, 100% { transform: translateX(0); }
    20% { transform: translateX(-6px); }
    45% { transform: translateX(5px); }
    70% { transform: translateX(-3px); }
  }
  @keyframes pgDrawCheck { to { stroke-dashoffset: 0; } }
  @keyframes pgToastTimer { from { transform: scaleX(1); } to { transform: scaleX(0); } }
  @media (prefers-reduced-motion: reduce) {
    .pg-spin { animation-duration: 1.2s !important; }
  }
  @media (prefers-reduced-motion: reduce) {
    *, *::before, *::after {
      animation-duration: 0.001ms !important;
      animation-iteration-count: 1 !important;
      transition-duration: 0.001ms !important;
    }
    .status-dot, .progress-seg.active, .cart-bar-btn { box-shadow: none !important; }
    .pg-theme-wave-ring { display: none !important; }
  }
  .empty { text-align: center; padding: 36px 20px; color: var(--text-muted); }
  .empty-icon { width: 48px; height: 48px; border-radius: var(--r-pill); background: var(--bg-elevated); display: inline-flex; align-items: center; justify-content: center; margin-bottom: 10px; color: var(--text-muted); border: 1px solid var(--border-subtle); }
  .footer-note { text-align: center; font-size: 11.5px; color: var(--text-subtle); padding: 8px 16px 20px; }
</style>
</head>
<body>
<header class="topbar">
  <div class="topbar-inner">
    <div class="brand-row">
      <div class="brand-mark" aria-hidden="true">
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 2v7c0 1.1.9 2 2 2h4a2 2 0 0 0 2-2V2"/><path d="M7 2v20"/><path d="M21 15V2a5 5 0 0 0-5 5v6c0 1.1.9 2 2 2h3Zm0 0v7"/></svg>
      </div>
      <div style="min-width:0">
        <h1 class="cafe-title" id="cafeName">$safeCafeName</h1>
        <p class="cafe-sub"><span id="tableZone">$safeZone</span><span>·</span><span id="connLabel">Local Wi-Fi</span></p>
      </div>
    </div>
    <div class="topbar-actions">
      <button type="button" class="theme-toggle-btn" id="themeToggleBtn" aria-label="Switch theme" title="Switch theme"></button>
      <div class="table-pill">
        <span class="status-dot" id="headerDot"></span>
        <span class="mono" id="tableCode">$safeTableCode</span>
      </div>
    </div>
  </div>
</header>

<div id="netBanner" class="net-banner hidden">
  <div class="left">
    <svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M2 2l20 20"/><path d="M8.5 16.5a5 5 0 0 1 7 0"/><path d="M5 12.859a10 10 0 0 1 5.17-2.69"/><path d="M19 12.859a10 10 0 0 0-2.007-1.523"/></svg>
    <span id="netBannerText">Offline — retrying local Wi-Fi...</span>
  </div>
  <button type="button" class="net-retry" id="netRetryBtn">Retry</button>
</div>

<div id="modeStrip" class="mode-strip hidden">
  <span id="modeStripText">Adding to active session</span>
  <button type="button" id="viewTrackerBtn">View Live Order</button>
</div>

<main class="shell">
  <section id="appRoot" class="page" aria-live="polite"></section>
  <p class="footer-note">Powered locally by PlateGrid Local · Zero internet required</p>
</main>

<div id="cartBarWrap" class="cart-bar hidden"></div>
<div id="modalRoot"></div>
<div id="toastRoot" class="toast-stack" aria-live="polite" aria-atomic="true"></div>

<script id="plategrid-bootstrap" type="application/json">$safeBootstrapJson</script>
$qrScriptTag
<script>
(function () {
  'use strict';

  var ICONS = {
    search: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/></svg>',
    x: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M18 6 6 18"/><path d="m6 6 12 12"/></svg>',
    plus: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>',
    minus: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M5 12h14"/></svg>',
    trash: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 6h18"/><path d="M19 6v14c0 1-1 2-2 2H7c-1 0-2-1-2-2V6"/><path d="M8 6V4c0-1 1-2 2-2h4c1 0 2 1 2 2v2"/></svg>',
    clock: '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><path d="M12 6v6l4 2"/></svg>',
    bag: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4Z"/><path d="M3 6h18"/><path d="M16 10a4 4 0 0 1-8 0"/></svg>',
    qr: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="5" height="5" x="3" y="3" rx="1"/><rect width="5" height="5" x="16" y="3" rx="1"/><rect width="5" height="5" x="3" y="16" rx="1"/><path d="M21 16h-3a2 2 0 0 0-2 2v3"/><path d="M21 21v.01"/><path d="M12 7v3a2 2 0 0 1-2 2H7"/><path d="M3 12h.01"/><path d="M12 3h.01"/><path d="M12 16v.01"/><path d="M16 12h1"/><path d="M21 12v.01"/><path d="M12 21v-1"/></svg>',
    check: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.3" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><path d="m9 12 2 2 4-4"/></svg>',
    back: '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m15 18-6-6 6-6"/></svg>',
    refresh: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/></svg>',
    chevron: '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m9 18 6-6-6-6"/></svg>',
    receipt: '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 2v20l2-1 2 1 2-1 2 1 2-1 2 1 2-1 2 1V2l-2 1-2-1-2 1-2-1-2 1-2-1-2 1Z"/><path d="M16 8h-6a2 2 0 1 0 0 4h4a2 2 0 1 1 0 4H8"/><path d="M12 17.5v-11"/></svg>',
    sun: '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2"/><path d="M12 20v2"/><path d="m4.93 4.93 1.41 1.41"/><path d="m17.66 17.66 1.41 1.41"/><path d="M2 12h2"/><path d="M20 12h2"/><path d="m6.34 17.66-1.41 1.41"/><path d="m19.07 4.93-1.41 1.41"/></svg>',
    moon: '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"/></svg>'
  };

  function esc(v) {
    return String(v == null ? '' : v)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function safeDiet(v) {
    return (v === 'veg' || v === 'nonVeg' || v === 'egg') ? v : 'veg';
  }

  function getOrCreateClientFp() {
    var key = 'pg_client_fp';
    try {
      var existing = window.localStorage.getItem(key);
      if (existing && /^[A-Za-z0-9_-]{16,64}\$/.test(existing)) return existing;
      var fp = '';
      if (window.crypto && window.crypto.getRandomValues) {
        var bytes = new Uint8Array(16);
        window.crypto.getRandomValues(bytes);
        for (var i = 0; i < bytes.length; i++) {
          fp += bytes[i].toString(16).padStart(2, '0');
        }
      } else {
        fp = 'fp' + Date.now().toString(36) + Math.random().toString(36).slice(2) + Math.random().toString(36).slice(2);
      }
      window.localStorage.setItem(key, fp);
      return fp;
    } catch (_) {
      return 'fp' + Date.now().toString(36) + Math.random().toString(36).slice(2);
    }
  }

  function captureAndStripQuerySig(bootObj) {
    var sig = (bootObj && typeof bootObj.tableSig === 'string') ? bootObj.tableSig.trim() : '';
    try {
      var params = new URLSearchParams(window.location.search || '');
      var qSig = (params.get('sig') || '').trim();
      if (qSig) sig = qSig;
      if (params.has('sig') || params.has('token') || params.has('t')) {
        params.delete('sig');
        params.delete('token');
        params.delete('t');
        var qs = params.toString();
        var cleanUrl = window.location.pathname + (qs ? '?' + qs : '') + (window.location.hash || '');
        if (window.history && typeof window.history.replaceState === 'function') {
          window.history.replaceState(null, '', cleanUrl);
        }
      }
    } catch (_) {}
    return sig;
  }

  function readBootstrap() {
    try {
      var el = document.getElementById('plategrid-bootstrap');
      return el ? JSON.parse(el.textContent || '{}') : {};
    } catch (_) {
      return {};
    }
  }

  var boot = readBootstrap();
  var TABLE_SIG = captureAndStripQuerySig(boot);
  var CLIENT_FP = getOrCreateClientFp();
  var initialTable = boot.table || {};
  var pathParts = window.location.pathname.split('/').filter(Boolean);
  var urlTableId = pathParts.length ? decodeURIComponent(pathParts[pathParts.length - 1]) : '';
  var TABLE_KEY = initialTable.id || urlTableId || 'table';
  var STORAGE_KEY = 'plategrid_session_' + TABLE_KEY;
  var WS_PATH = (boot && typeof boot.wsPath === 'string' && boot.wsPath.charAt(0) === '/') ? boot.wsPath : '/ws';

  function publicHeaders(extra) {
    var h = extra ? Object.assign({}, extra) : {};
    if (TABLE_SIG) h['X-Table-Sig'] = TABLE_SIG;
    if (CLIENT_FP) h['X-Client-Fp'] = CLIENT_FP;
    return h;
  }

  var state = {
    restaurant: boot.restaurant || { name: 'PlateGrid Cafe', currencySymbol: '₹', gstEnabledByDefault: true, defaultGstPercent: 5, enableCustomerSelfOrder: true },
    table: initialTable,
    categories: Array.isArray(boot.categories) ? boot.categories : [],
    items: Array.isArray(boot.items) ? boot.items : [],
    view: 'browse', // 'browse' | 'cart' | 'qr' | 'active' | 'closed'
    search: '',
    dietFilter: 'all', // 'all' | 'veg' | 'nonVeg' | 'egg'
    categoryId: 'all',
    cart: [], // [{key, menuItemId, name, variantName, addOns, qty, unitPrice, gstPercent, notes, dietaryType}]
    customerNote: '',
    session: null, // {sessionId, token, tableId, tableCode, status, qrPayload, draftItems, customerNote, subtotal, totalTax, estimatedTotal, verifiedAt, closedAt}
    kots: [],
    closedSummary: null,
    submitting: false,
    checkingStatus: false,
    retryingNet: false,
    modalItem: null,
    modalDraft: null,
    wsConnected: false,
    offlineMsg: '',
    lastCartCount: 0,
    themeTransitioning: false
  };

  var ws = null;
  var wsRetryTimer = null;
  var wsHeartbeatTimer = null;
  var wsAttempts = 0;
  var pollTimer = null;

  // --- Persistence Helpers ---
  function loadStoredSession() {
    try {
      var raw = window.localStorage.getItem(STORAGE_KEY);
      if (!raw) return null;
      var parsed = JSON.parse(raw);
      if (parsed && parsed.sessionId && parsed.token) return parsed;
    } catch (_) {}
    return null;
  }

  function saveStoredSession(sess) {
    try {
      if (!sess || !sess.sessionId || !sess.token) {
        window.localStorage.removeItem(STORAGE_KEY);
        return;
      }
      var status = sess.status || 'draftQr';
      var record = {
        sessionId: sess.sessionId,
        token: sess.token,
        tableId: sess.tableId || state.table.id || TABLE_KEY,
        tableCode: sess.tableCode || state.table.code || TABLE_KEY,
        status: status,
        draftItems: sess.draftItems || [],
        customerNote: sess.customerNote || '',
        subtotal: sess.subtotal || 0,
        totalTax: sess.totalTax || 0,
        estimatedTotal: sess.estimatedTotal || 0
      };
      if (status === 'draftQr') {
        record.qrPayload = sess.qrPayload || buildCartQrPayload(sess);
      }
      window.localStorage.setItem(STORAGE_KEY, JSON.stringify(record));
    } catch (_) {}
  }

  function clearStoredSession() {
    try { window.localStorage.removeItem(STORAGE_KEY); } catch (_) {}
  }

  function buildCartQrPayload(sess) {
    return JSON.stringify({
      type: 'PLATEGRID_CART',
      sessionId: sess.sessionId,
      tableId: sess.tableId || state.table.id || TABLE_KEY,
      tableCode: sess.tableCode || state.table.code || TABLE_KEY,
      token: sess.token
    });
  }

  // --- Formatters ---
  function money(val) {
    var n = Number(val || 0);
    var sym = state.restaurant.currencySymbol || '₹';
    if (isNaN(n)) n = 0;
    return sym + n.toFixed(2).replace(/\\.00\$/, '');
  }

  var activeToasts = [];
  function toastIconSvg(type) {
    if (type === 'success') {
      return '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><path class="toast-check-path" d="m5 13 4 4L19 7"/></svg>';
    }
    if (type === 'error') {
      return '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 8v5"/><path d="M12 16h.01"/></svg>';
    }
    if (type === 'warning') {
      return '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="m10.29 3.86-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0Z"/><path d="M12 9v4"/><path d="M12 17h.01"/></svg>';
    }
    return '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 16v-4"/><path d="M12 8h.01"/></svg>';
  }

  function dismissToastItem(entry) {
    if (!entry || entry.leaving) return;
    entry.leaving = true;
    if (entry.timer) clearTimeout(entry.timer);
    if (entry.el) entry.el.classList.add('toast-leaving');
    setTimeout(function () {
      activeToasts = activeToasts.filter(function (t) { return t !== entry; });
      if (entry.el && entry.el.parentNode) entry.el.parentNode.removeChild(entry.el);
    }, 170);
  }

  function toast(msg, opts) {
    var root = document.getElementById('toastRoot');
    if (!root) return;
    opts = opts || {};
    var type = opts.type || 'info';
    var dedupeKey = opts.dedupeKey || null;
    var duration = opts.duration || (type === 'error' ? 4200 : 2800);

    if (dedupeKey) {
      var existing = activeToasts.find(function (t) { return t.dedupeKey === dedupeKey && !t.leaving; });
      if (existing) {
        existing.count += 1;
        existing.msgEl.textContent = msg;
        existing.countEl.textContent = '×' + existing.count;
        existing.countEl.classList.remove('hidden');
        if (existing.timer) clearTimeout(existing.timer);
        if (existing.progEl) {
          existing.progEl.style.animation = 'none';
          void existing.progEl.offsetWidth;
          existing.progEl.style.animation = 'pgToastTimer ' + duration + 'ms linear forwards';
        }
        existing.timer = setTimeout(function () { dismissToastItem(existing); }, duration);
        return;
      }
    }

    if (activeToasts.length >= 3) {
      dismissToastItem(activeToasts[0]);
    }

    var el = document.createElement('div');
    el.className = 'toast-item toast-' + type;
    el.setAttribute('role', type === 'error' ? 'alert' : 'status');
    el.innerHTML =
      '<span class="toast-icon">' + toastIconSvg(type) + '</span>' +
      '<span class="toast-msg"></span>' +
      '<span class="toast-count hidden"></span>' +
      '<div class="toast-progress" style="animation:pgToastTimer ' + duration + 'ms linear forwards"></div>';
    var msgEl = el.querySelector('.toast-msg');
    var countEl = el.querySelector('.toast-count');
    var progEl = el.querySelector('.toast-progress');
    msgEl.textContent = msg;

    var entry = { el: el, msgEl: msgEl, countEl: countEl, progEl: progEl, dedupeKey: dedupeKey, count: 1, timer: null, leaving: false };
    var startX = 0;
    el.addEventListener('click', function () { dismissToastItem(entry); });
    el.addEventListener('touchstart', function (e) { startX = e.touches[0].clientX; }, { passive: true });
    el.addEventListener('touchend', function (e) {
      var dx = (e.changedTouches[0] ? e.changedTouches[0].clientX : startX) - startX;
      if (Math.abs(dx) > 48) dismissToastItem(entry);
    }, { passive: true });

    root.appendChild(el);
    activeToasts.push(entry);
    entry.timer = setTimeout(function () { dismissToastItem(entry); }, duration);
  }

  function setOffline(msg) {
    state.offlineMsg = msg || '';
    var banner = document.getElementById('netBanner');
    var label = document.getElementById('netBannerText');
    var conn = document.getElementById('connLabel');
    var dot = document.getElementById('headerDot');
    if (msg) {
      banner.classList.remove('hidden');
      label.textContent = msg;
      conn.textContent = 'Reconnecting...';
      dot.className = 'status-dot amber';
    } else {
      banner.classList.add('hidden');
      conn.textContent = state.wsConnected ? 'Live Sync' : 'Local Wi-Fi';
      if (state.session && state.session.status === 'draftQr') {
        dot.className = 'status-dot amber';
      } else if (state.session && state.session.status === 'closed') {
        dot.className = 'status-dot crimson';
      } else {
        dot.className = 'status-dot';
      }
    }
  }

  function itemCartKey(menuItemId, variantName, addOns, notes) {
    var ao = (addOns || []).map(function (a) { return a.name; }).sort().join('|');
    return [menuItemId, variantName || '', ao, (notes || '').trim()].join('::');
  }

  function computeCartTotals(lines) {
    var subtotal = 0;
    var tax = 0;
    var count = 0;
    for (var i = 0; i < lines.length; i++) {
      var l = lines[i];
      if (l.isVoided) continue;
      var addOnSum = (l.addOns || []).reduce(function (s, a) { return s + Number(a.price || 0); }, 0);
      var eff = Number(l.unitPrice || 0) + addOnSum;
      var lineSub = eff * Number(l.qty || 0);
      var gstPct = state.restaurant.gstEnabledByDefault === false ? 0 : Number(l.gstPercent != null ? l.gstPercent : (state.restaurant.defaultGstPercent || 5));
      subtotal += lineSub;
      tax += lineSub * (gstPct / 100);
      count += Number(l.qty || 0);
    }
    return {
      subtotal: Math.round(subtotal * 100) / 100,
      tax: Math.round(tax * 100) / 100,
      total: Math.round((subtotal + tax) * 100) / 100,
      count: count
    };
  }

  function isVerifiedMode() {
    return !!(state.session && state.session.status === 'waiterVerified');
  }

  function isBillingMode() {
    return !!(state.session && state.session.status === 'billing');
  }

  // --- API Calls ---
  function fetchTableMenu() {
    var targetId = encodeURIComponent(state.table.id || urlTableId || TABLE_KEY);
    return fetch('/api/v1/public/table/' + targetId, {
      cache: 'no-store',
      credentials: 'same-origin',
      headers: publicHeaders()
    })
      .then(function (res) {
        if (!res.ok) throw new Error('Menu unavailable (' + res.status + ')');
        return res.json();
      })
      .then(function (data) {
        setOffline('');
        if (data.restaurant) state.restaurant = data.restaurant;
        if (data.table) state.table = data.table;
        if (Array.isArray(data.categories)) state.categories = data.categories;
        if (Array.isArray(data.items)) state.items = data.items;
        updateHeader();
        render();
      })
      .catch(function () {
        setOffline('Unable to reach local host server. Check cafe Wi-Fi.');
      });
  }

  function pollSessionStatus() {
    if (!state.session || !state.session.sessionId || !state.session.token) return Promise.resolve(false);
    if (state.view === 'closed') return Promise.resolve(false);
    var url = '/api/v1/public/session/' + encodeURIComponent(state.session.sessionId);
    return fetch(url, {
      cache: 'no-store',
      credentials: 'same-origin',
      headers: publicHeaders({ 'X-Session-Token': state.session.token })
    })
      .then(function (res) {
        if (res.status === 403 || res.status === 409) {
          handleSessionClosed('Session closed or token expired.');
          return null;
        }
        if (res.status === 404) {
          handleSessionClosed('This session is no longer active.');
          return null;
        }
        if (!res.ok) throw new Error('Poll failed');
        return res.json();
      })
      .then(function (data) {
        if (!data) return false;
        setOffline('');
        applySessionSnapshot(data);
        return true;
      })
      .catch(function () {
        setOffline('Wi-Fi connection dropped — retrying status sync...');
        return false;
      });
  }

  function applySessionSnapshot(data) {
    if (!data || !state.session) return;
    var prevStatus = state.session.status;
    var tokenRotated = false;
    if (typeof data.rotatedToken === 'string' && data.rotatedToken.trim()) {
      state.session.token = data.rotatedToken.trim();
      tokenRotated = true;
    }
    state.session.status = data.status || state.session.status;
    if (state.session.status !== 'draftQr') {
      state.session.qrPayload = '';
    }
    state.session.draftItems = Array.isArray(data.draftItems) ? data.draftItems : state.session.draftItems;
    state.session.customerNote = data.customerNote != null ? data.customerNote : state.session.customerNote;
    state.session.verifiedAt = data.verifiedAt || state.session.verifiedAt;
    state.session.closedAt = data.closedAt || state.session.closedAt;
    if (Array.isArray(data.kots)) state.kots = data.kots;
    saveStoredSession(state.session);
    if (tokenRotated) sendWsRegister();

    if (state.session.status === 'closed') {
      handleSessionClosed('Thank you for dining with us!');
      return;
    }

    if (state.session.status === 'billing' && (state.view === 'browse' || state.view === 'cart')) {
      state.cart = [];
      state.view = 'active';
      toast('Bill printed. Please ask your waiter to add items.');
    } else if ((state.session.status === 'waiterVerified' || state.session.status === 'billing') &&
        (prevStatus === 'draftQr' || state.view === 'qr')) {
      state.view = 'active';
      toast('Waiter verified your order! Self-order mode unlocked.');
    }
    updateHeader();
    render();
  }

  function handleSessionClosed(reason) {
    stopPolling();
    var allLines = [];
    if (state.kots && state.kots.length) {
      for (var i = 0; i < state.kots.length; i++) {
        var kot = state.kots[i];
        if (kot.status === 'voided') continue;
        var items = kot.items || [];
        for (var j = 0; j < items.length; j++) allLines.push(items[j]);
      }
    } else if (state.session && state.session.draftItems) {
      allLines = state.session.draftItems;
    }
    state.closedSummary = {
      sessionId: state.session ? state.session.sessionId : '',
      tableCode: state.table.code || TABLE_KEY,
      reason: reason || 'Session closed.',
      lines: allLines,
      totals: computeCartTotals(allLines)
    };
    state.cart = [];
    if (state.session) state.session.status = 'closed';
    clearStoredSession();
    state.view = 'closed';
    updateHeader();
    render();
  }

  function submitDraftCart() {
    if (!state.cart.length || state.submitting) return;
    state.submitting = true;
    render();
    var payload = {
      tableId: state.table.id || TABLE_KEY,
      customerNote: state.customerNote.trim(),
      items: state.cart.map(function (c) {
        return {
          menuItemId: c.menuItemId,
          variantName: c.variantName || null,
          addOns: (c.addOns || []).map(function (a) { return { name: a.name }; }),
          qty: c.qty,
          notes: c.notes || ''
        };
      })
    };
    fetch('/api/v1/public/session/draft', {
      method: 'POST',
      credentials: 'same-origin',
      headers: publicHeaders({ 'Content-Type': 'application/json' }),
      body: JSON.stringify(payload)
    })
      .then(function (res) {
        return res.json().then(function (body) { return { ok: res.ok, body: body }; });
      })
      .then(function (result) {
        state.submitting = false;
        if (!result.ok) {
          toast((result.body && result.body.error) || 'Could not generate waiter QR.', { type: 'error' });
          render();
          return;
        }
        var d = result.body;
        var qrPayload = JSON.stringify({
          type: 'PLATEGRID_CART',
          sessionId: d.sessionId,
          tableId: d.tableId,
          tableCode: d.tableCode,
          token: d.token
        });
        state.session = {
          sessionId: d.sessionId,
          token: d.token,
          tableId: d.tableId,
          tableCode: d.tableCode,
          status: d.status || 'draftQr',
          qrPayload: qrPayload,
          draftItems: d.items || state.cart.slice(),
          customerNote: d.customerNote || state.customerNote.trim(),
          subtotal: d.subtotal || 0,
          totalTax: d.totalTax || 0,
          estimatedTotal: d.estimatedTotal || 0
        };
        state.kots = [];
        state.cart = [];
        saveStoredSession(state.session);
        state.view = 'qr';
        setOffline('');
        startPolling();
        connectWs();
        sendWsRegister();
        updateHeader();
        toast('Order sent to waiter! Show QR to confirm.', { type: 'success', dedupeKey: 'draft-qr' });
        render();
      })
      .catch(function () {
        state.submitting = false;
        setOffline('Network error creating QR cart. Tap to retry.');
        toast('Unable to reach server. Please retry.', { type: 'error', dedupeKey: 'net-err' });
        render();
      });
  }

  function submitSelfOrder(retriedAfterRotation) {
    if (!state.cart.length || !isVerifiedMode() || state.submitting) return;
    state.submitting = true;
    render();
    var payload = {
      token: state.session.token,
      note: state.customerNote.trim(),
      items: state.cart.map(function (c) {
        return {
          menuItemId: c.menuItemId,
          variantName: c.variantName || null,
          addOns: (c.addOns || []).map(function (a) { return { name: a.name }; }),
          qty: c.qty,
          notes: c.notes || ''
        };
      })
    };
    fetch('/api/v1/public/session/' + encodeURIComponent(state.session.sessionId) + '/self-order', {
      method: 'POST',
      credentials: 'same-origin',
      headers: publicHeaders({
        'Content-Type': 'application/json',
        'X-Session-Token': state.session.token
      }),
      body: JSON.stringify(payload)
    })
      .then(function (res) {
        return res.json().then(function (body) { return { status: res.status, ok: res.ok, body: body }; });
      })
      .then(function (result) {
        state.submitting = false;
        if (result.status === 403 && result.body && result.body.tokenRotated && !retriedAfterRotation) {
          pollSessionStatus().then(function (refreshed) {
            if (refreshed && isVerifiedMode() && state.cart.length) {
              submitSelfOrder(true);
            } else {
              render();
            }
          });
          return;
        }
        if (result.status === 403 || result.status === 409) {
          if (result.body && result.body.status === 'closed') {
            handleSessionClosed('Session closed by cashier.');
            return;
          }
          toast((result.body && result.body.error) || 'Session cannot accept self-orders right now.', { type: 'warning' });
          pollSessionStatus();
          render();
          return;
        }
        if (!result.ok) {
          toast((result.body && result.body.error) || 'Order could not be sent.', { type: 'error' });
          render();
          return;
        }
        if (result.body && result.body.kot) {
          upsertKot(result.body.kot);
        }
        state.cart = [];
        state.customerNote = '';
        state.view = 'active';
        setOffline('');
        toast('Sent to kitchen! Tracking live status.', { type: 'success', dedupeKey: 'kot-sent' });
        render();
      })
      .catch(function () {
        state.submitting = false;
        setOffline('Wi-Fi dropped — order not sent. Please retry.');
        toast('Failed to send order. Check Wi-Fi.', { type: 'error', dedupeKey: 'net-err' });
        render();
      });
  }

  function upsertKot(kot) {
    if (!kot || !kot.id) return;
    var found = false;
    for (var i = 0; i < state.kots.length; i++) {
      if (state.kots[i].id === kot.id) {
        state.kots[i] = kot;
        found = true;
        break;
      }
    }
    if (!found) state.kots.unshift(kot);
  }

  // --- Polling & WebSocket ---
  function startPolling() {
    stopPolling();
    pollTimer = setInterval(pollSessionStatus, 3000);
  }
  function stopPolling() {
    if (pollTimer) { clearInterval(pollTimer); pollTimer = null; }
  }

  function sendWsRegister() {
    if (!ws || ws.readyState !== 1) return;
    try {
      var regFrame = {
        type: 'REGISTER',
        deviceId: 'cust-' + (state.table.code || TABLE_KEY) + '-' + CLIENT_FP.slice(0, 6),
        name: 'Table ' + (state.table.code || TABLE_KEY) + ' Guest',
        role: 'customer',
        tableId: state.table.id || TABLE_KEY,
        clientFp: CLIENT_FP
      };
      if (TABLE_SIG) regFrame.tableSig = TABLE_SIG;
      if (state.session && state.session.sessionId) {
        regFrame.sessionId = state.session.sessionId;
        if (state.session.token) regFrame.sessionToken = state.session.token;
      }
      ws.send(JSON.stringify(regFrame));
    } catch (_) {}
  }

  function connectWs() {
    if (ws && (ws.readyState === 0 || ws.readyState === 1)) return;
    if (wsRetryTimer) { clearTimeout(wsRetryTimer); wsRetryTimer = null; }
    var proto = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
    var url = proto + '//' + window.location.host + WS_PATH;
    try {
      ws = new WebSocket(url);
    } catch (_) {
      scheduleWsReconnect();
      return;
    }

    ws.onopen = function () {
      state.wsConnected = true;
      wsAttempts = 0;
      setOffline('');
      sendWsRegister();
      if (wsHeartbeatTimer) clearInterval(wsHeartbeatTimer);
      wsHeartbeatTimer = setInterval(function () {
        if (ws && ws.readyState === 1) {
          try { ws.send(JSON.stringify({ type: 'HEARTBEAT' })); } catch (_) {}
        }
      }, 25000);
    };

    ws.onmessage = function (evt) {
      var msg;
      try { msg = JSON.parse(evt.data); } catch (_) { return; }
      if (!msg || !msg.type) return;
      var payload = msg.payload || {};
      var mySid = state.session ? state.session.sessionId : null;

      if (msg.type === 'MENU_UPDATED') {
        fetchTableMenu();
        return;
      }
      if (!mySid) return;

      if (msg.type === 'SESSION_VERIFIED' && payload.sessionId === mySid) {
        state.session.status = 'waiterVerified';
        state.session.qrPayload = '';
        state.session.verifiedAt = payload.verifiedAt || new Date().toISOString();
        saveStoredSession(state.session);
        state.view = 'active';
        toast('Session verified! You can now add more items directly.', { type: 'success', dedupeKey: 'verified' });
        pollSessionStatus();
        updateHeader();
        render();
      } else if (msg.type === 'SESSION_CLOSED' && payload.sessionId === mySid) {
        handleSessionClosed('Thank you for dining with us!');
      } else if ((msg.type === 'KOT_CREATED' || msg.type === 'KOT_UPDATED') && payload.sessionId === mySid) {
        upsertKot(payload);
        render();
      }
    };

    ws.onclose = function () {
      state.wsConnected = false;
      if (wsHeartbeatTimer) { clearInterval(wsHeartbeatTimer); wsHeartbeatTimer = null; }
      ws = null;
      scheduleWsReconnect();
    };
    ws.onerror = function () {
      try { ws.close(); } catch (_) {}
    };
  }

  function scheduleWsReconnect() {
    if (wsRetryTimer || state.view === 'closed') return;
    var delay = Math.min(1000 * Math.pow(2, Math.min(wsAttempts, 4)), 12000);
    wsAttempts++;
    wsRetryTimer = setTimeout(function () {
      wsRetryTimer = null;
      connectWs();
    }, delay);
  }

  // --- Cart Operations ---
  function addSimpleOrOpenModal(itemId) {
    var item = state.items.find(function (m) { return m.id === itemId; });
    if (!item || item.isAvailable === false) return;
    var hasCustom = (item.variants && item.variants.length) || (item.addOns && item.addOns.length);
    if (hasCustom) {
      openItemModal(item);
      return;
    }
    var key = itemCartKey(item.id, null, [], '');
    var existing = state.cart.find(function (c) { return c.key === key; });
    if (existing) {
      existing.qty += 1;
    } else {
      state.cart.push({
        key: key,
        menuItemId: item.id,
        name: item.name,
        variantName: null,
        addOns: [],
        qty: 1,
        unitPrice: Number(item.price || 0),
        gstPercent: Number(item.gstPercent != null ? item.gstPercent : 5),
        notes: '',
        dietaryType: item.dietaryType || 'veg'
      });
    }
    toast('Added ' + item.name + ' to cart', { type: 'success', dedupeKey: 'cart-add' });
    render();
  }

  function changeSimpleQty(itemId, delta) {
    var idx = -1;
    for (var i = state.cart.length - 1; i >= 0; i--) {
      if (state.cart[i].menuItemId === itemId) { idx = i; break; }
    }
    if (idx < 0) {
      if (delta > 0) addSimpleOrOpenModal(itemId);
      return;
    }
    var itemName = state.cart[idx].name;
    state.cart[idx].qty += delta;
    if (state.cart[idx].qty <= 0) state.cart.splice(idx, 1);
    if (delta > 0) {
      toast('Added ' + itemName + ' to cart', { type: 'success', dedupeKey: 'cart-add' });
    }
    render();
  }

  function changeCartKeyQty(key, delta) {
    var idx = state.cart.findIndex(function (c) { return c.key === key; });
    if (idx < 0) return;
    state.cart[idx].qty += delta;
    if (state.cart[idx].qty <= 0) state.cart.splice(idx, 1);
    render();
  }

  function qtyInCartForItem(itemId) {
    return state.cart.reduce(function (sum, c) {
      return c.menuItemId === itemId ? sum + c.qty : sum;
    }, 0);
  }

  function openItemModal(item) {
    var defaultVariant = (item.variants && item.variants.length) ? item.variants[0] : null;
    state.modalItem = item;
    state.modalDraft = {
      variantName: defaultVariant ? defaultVariant.name : null,
      unitPrice: defaultVariant ? Number(defaultVariant.price) : Number(item.price || 0),
      addOns: [],
      qty: 1,
      notes: ''
    };
    renderModal();
  }

  function closeModal() {
    state.modalItem = null;
    state.modalDraft = null;
    document.getElementById('modalRoot').innerHTML = '';
  }

  function confirmModalAdd() {
    var item = state.modalItem;
    var draft = state.modalDraft;
    if (!item || !draft) return;
    var key = itemCartKey(item.id, draft.variantName, draft.addOns, draft.notes);
    var existing = state.cart.find(function (c) { return c.key === key; });
    if (existing) {
      existing.qty += draft.qty;
    } else {
      state.cart.push({
        key: key,
        menuItemId: item.id,
        name: item.name,
        variantName: draft.variantName,
        addOns: draft.addOns.slice(),
        qty: draft.qty,
        unitPrice: draft.unitPrice,
        gstPercent: Number(item.gstPercent != null ? item.gstPercent : 5),
        notes: (draft.notes || '').trim(),
        dietaryType: item.dietaryType || 'veg'
      });
    }
    closeModal();
    toast('Added ' + item.name + ' to cart', { type: 'success', dedupeKey: 'cart-add' });
    render();
  }

  // --- Rendering ---
  function updateHeader() {
    document.getElementById('cafeName').textContent = state.restaurant.name || 'PlateGrid Cafe';
    document.getElementById('tableCode').textContent = state.table.code || TABLE_KEY;
    document.getElementById('tableZone').textContent = state.table.zone || 'Main Hall';
    var dot = document.getElementById('headerDot');
    if (state.offlineMsg) {
      dot.className = 'status-dot amber';
    } else if (state.session && state.session.status === 'draftQr') {
      dot.className = 'status-dot amber';
    } else if (state.session && state.session.status === 'closed') {
      dot.className = 'status-dot crimson';
    } else {
      dot.className = 'status-dot';
    }
    var strip = document.getElementById('modeStrip');
    if (isVerifiedMode() && (state.view === 'browse' || state.view === 'cart')) {
      strip.classList.remove('hidden');
      document.getElementById('modeStripText').textContent =
        'Session ' + state.session.sessionId + ' active · Adding add-on KOT';
    } else {
      strip.classList.add('hidden');
    }
  }

  function render() {
    updateHeader();
    var root = document.getElementById('appRoot');
    if (state.view === 'cart') {
      root.innerHTML = renderCartView();
    } else if (state.view === 'qr') {
      root.innerHTML = renderQrView();
      renderQrSvgIntoStage();
    } else if (state.view === 'active') {
      root.innerHTML = renderActiveSessionView();
    } else if (state.view === 'closed') {
      root.innerHTML = renderClosedView();
    } else {
      root.innerHTML = renderBrowseView();
    }
    renderStickyCartBar();
    bindViewEvents();
  }

  function renderMenuListHtml() {
    var q = state.search.trim().toLowerCase();
    var filtered = state.items.filter(function (item) {
      if (state.dietFilter !== 'all' && item.dietaryType !== state.dietFilter) return false;
      if (state.categoryId !== 'all' && item.categoryId !== state.categoryId) return false;
      if (q) {
        var hay = (item.name + ' ' + (item.description || '')).toLowerCase();
        if (hay.indexOf(q) === -1) return false;
      }
      return true;
    });

    if (!filtered.length) {
      return '<div class="card empty"><div class="empty-icon">' + ICONS.search + '</div>' +
        '<p style="margin:0;font-weight:700;color:var(--text-primary)">No matching dishes</p>' +
        '<p style="margin:4px 0 0;font-size:13px">Try clearing your search or dietary filter.</p></div>';
    }
    return '<div class="menu-grid">' + filtered.map(renderDishCard).join('') + '</div>';
  }

  function renderBrowseView() {
    var activeBanner = '';
    if (state.session && state.session.status === 'draftQr') {
      activeBanner = '<div class="banner amber" style="cursor:pointer" data-action="go-qr">' +
        '<span class="status-dot amber" style="margin-top:6px"></span>' +
        '<div style="flex:1"><p class="banner-title">Waiting for waiter verification</p>' +
        '<p class="banner-sub">Tap to reopen your QR code (<span class="mono">' + esc(state.session.sessionId) + '</span>)</p></div>' +
        ICONS.chevron + '</div>';
    }

    var searchHtml = '<div class="search-wrap">' + ICONS.search +
      '<input id="searchInput" class="search-input" type="search" placeholder="Search dishes, beverages..." value="' + esc(state.search) + '">' +
      '<button type="button" id="searchClearBtn" class="search-clear' + (state.search ? '' : ' hidden') + '" data-action="clear-search" aria-label="Clear search">' + ICONS.x + '</button>' +
      '</div>';

    var dietRow = '<div class="chip-row">' +
      dietPill('all', 'All', '') +
      dietPill('veg', 'Veg', 'veg') +
      dietPill('nonVeg', 'Non-Veg', 'nonveg') +
      dietPill('egg', 'Egg', 'egg') +
      '</div>';

    var catRow = '<div class="chip-row">' +
      '<button type="button" class="pill cat ' + (state.categoryId === 'all' ? 'active' : '') + '" data-cat="all">All Menu</button>' +
      state.categories.map(function (c) {
        return '<button type="button" class="pill cat ' + (state.categoryId === c.id ? 'active' : '') + '" data-cat="' + esc(c.id) + '">' + esc(c.name) + '</button>';
      }).join('') +
      '</div>';

    return activeBanner + searchHtml + dietRow + catRow +
      '<div id="menuListContainer">' + renderMenuListHtml() + '</div>';
  }

  function dietPill(val, label, cls) {
    var active = state.dietFilter === val ? 'active' : '';
    var dot = val === 'all' ? '' : '<span class="diet ' + safeDiet(val) + '"></span>';
    return '<button type="button" class="pill ' + cls + ' ' + active + '" data-diet="' + esc(val) + '">' + dot + esc(label) + '</button>';
  }

  function renderDishCard(item) {
    var soldOut = item.isAvailable === false;
    var hasCustom = (item.variants && item.variants.length) || (item.addOns && item.addOns.length);
    var inCartQty = qtyInCartForItem(item.id);
    var minPrice = item.price;
    if (item.variants && item.variants.length) {
      minPrice = item.variants.reduce(function (m, v) { return Math.min(m, Number(v.price || 0)); }, Number(item.variants[0].price || 0));
    }

    var actionHtml = '';
    if (soldOut) {
      actionHtml = '<span class="badge crimson">Sold out</span>';
    } else if (inCartQty > 0 && !hasCustom) {
      actionHtml = '<div class="stepper">' +
        '<button type="button" data-qty-item="' + esc(item.id) + '" data-delta="-1" aria-label="Decrease">' + ICONS.minus + '</button>' +
        '<span class="mono">' + inCartQty + '</span>' +
        '<button type="button" data-qty-item="' + esc(item.id) + '" data-delta="1" aria-label="Increase">' + ICONS.plus + '</button>' +
        '</div>';
    } else {
      var btnLabel = hasCustom ? (inCartQty > 0 ? 'Add +' + inCartQty : 'Customize') : 'Add';
      actionHtml = '<button type="button" class="btn-add" data-add-item="' + esc(item.id) + '">' + ICONS.plus + esc(btnLabel) + '</button>';
    }

    var badges = '<span class="diet ' + safeDiet(item.dietaryType) + '"></span>';
    if (item.isBestSeller) badges += '<span class="badge brand">Best Seller</span>';
    if (hasCustom) badges += '<span class="badge">Customizable</span>';

    return '<article class="dish-card ' + (soldOut ? 'soldout' : '') + '">' +
      '<div>' +
        '<div class="dish-meta">' + badges + '</div>' +
        '<h3 class="dish-name">' + esc(item.name) + '</h3>' +
        (item.description ? '<p class="dish-desc">' + esc(item.description) + '</p>' : '') +
      '</div>' +
      '<div class="dish-foot">' +
        '<div>' +
          '<div class="dish-price mono">' + (hasCustom && item.variants && item.variants.length > 1 ? 'From ' : '') + esc(money(minPrice)) + '</div>' +
          '<div class="dish-prep">' + ICONS.clock + ' ' + esc(item.prepTimeMinutes || 12) + ' min</div>' +
        '</div>' +
        actionHtml +
      '</div>' +
    '</article>';
  }

  function renderCartView() {
    var totals = computeCartTotals(state.cart);
    var isAddOn = isVerifiedMode();
    var header = '<div class="view-header">' +
      '<button type="button" class="btn btn-outline" data-action="go-browse">' + ICONS.back + 'Menu</button>' +
      '<h2 class="view-title">' + (isAddOn ? 'Add-On Order' : 'Review Cart') + '</h2>' +
      '<span class="badge ' + (isAddOn ? 'teal' : 'brand') + ' mono">' + esc(state.table.code || TABLE_KEY) + '</span>' +
      '</div>';

    if (!state.cart.length) {
      return header + '<div class="card empty">' +
        '<div class="empty-icon">' + ICONS.bag + '</div>' +
        '<p style="margin:0;font-weight:700;color:var(--text-primary)">Your cart is empty</p>' +
        '<p style="margin:4px 0 16px;font-size:13px">Add dishes from the menu to get started.</p>' +
        '<button type="button" class="btn btn-primary" data-action="go-browse">Browse Menu</button>' +
        '</div>';
    }

    var linesHtml = state.cart.map(function (c) {
      var aoText = (c.addOns || []).map(function (a) { return a.name; }).join(', ');
      var subParts = [];
      if (c.variantName) subParts.push(c.variantName);
      if (aoText) subParts.push('+' + aoText);
      var lineEff = Number(c.unitPrice || 0) + (c.addOns || []).reduce(function (s, a) { return s + Number(a.price || 0); }, 0);
      return '<div class="cart-item">' +
        '<div style="min-width:0;flex:1">' +
          '<div style="display:flex;align-items:center;gap:6px">' +
            '<span class="diet ' + safeDiet(c.dietaryType) + '"></span>' +
            '<strong style="font-size:14.5px">' + esc(c.name) + '</strong>' +
          '</div>' +
          (subParts.length ? '<div class="cart-item-sub">' + esc(subParts.join(' · ')) + '</div>' : '') +
          (c.notes ? '<div class="cart-item-note">Note: ' + esc(c.notes) + '</div>' : '') +
          '<div class="mono" style="font-size:13.5px;font-weight:600;margin-top:6px">' + esc(money(lineEff * c.qty)) + '</div>' +
        '</div>' +
        '<div class="stepper">' +
          '<button type="button" data-qty-key="' + esc(c.key) + '" data-delta="-1" aria-label="Remove one">' + (c.qty === 1 ? ICONS.trash : ICONS.minus) + '</button>' +
          '<span class="mono">' + c.qty + '</span>' +
          '<button type="button" data-qty-key="' + esc(c.key) + '" data-delta="1" aria-label="Add one">' + ICONS.plus + '</button>' +
        '</div>' +
      '</div>';
    }).join('');

    var noteLabel = isAddOn ? 'Kitchen Note (Optional)' : 'Table Note (Optional)';
    var ctaLabel = state.submitting
      ? (isAddOn ? 'Sending to Kitchen...' : 'Generating QR...')
      : (isAddOn ? 'Send Add-On Order to Kitchen' : 'Generate Waiter QR');
    var ctaClass = isAddOn ? 'btn-teal' : 'btn-primary';
    var ctaIcon = state.submitting
      ? '<span class="pg-spin" aria-hidden="true"></span>'
      : (isAddOn ? ICONS.check : ICONS.qr);

    return header +
      '<div class="card">' + linesHtml + '</div>' +
      '<div class="card">' +
        '<label for="tableNoteInput" class="option-label" style="display:block">' + noteLabel + '</label>' +
        '<textarea id="tableNoteInput" class="note-input" rows="2" placeholder="Less spicy, serve starters first, allergies...">' + esc(state.customerNote) + '</textarea>' +
      '</div>' +
      '<div class="card">' +
        '<div class="summary-row"><span>Subtotal</span><span class="mono">' + esc(money(totals.subtotal)) + '</span></div>' +
        '<div class="summary-row"><span>Estimated GST</span><span class="mono">' + esc(money(totals.tax)) + '</span></div>' +
        '<div class="summary-row total"><span>Estimated Total</span><span class="mono">' + esc(money(totals.total)) + '</span></div>' +
        '<p style="margin:8px 0 14px;font-size:12px;color:var(--text-muted)">' +
          (isAddOn ? 'Verified session: this order goes straight to the kitchen.' : 'Show the next QR code to your waiter to verify and send your first KOT.') +
        '</p>' +
        '<button type="button" class="btn ' + ctaClass + ' btn-block" id="submitCartBtn" ' + (state.submitting ? 'disabled aria-busy="true"' : '') + '>' + ctaIcon + ctaLabel + '</button>' +
      '</div>';
  }

  function renderQrView() {
    var sess = state.session;
    if (!sess) return renderBrowseView();
    var lines = sess.draftItems || [];
    var totals = computeCartTotals(lines);

    var linesHtml = lines.map(function (c) {
      var aoText = (c.addOns || []).map(function (a) { return a.name; }).join(', ');
      return '<div class="kot-line">' +
        '<div class="kot-line-left">' +
          '<span class="kot-qty mono">' + esc(c.qty) + '×</span>' +
          '<div><div>' + esc(c.name) + (c.variantName ? ' (' + esc(c.variantName) + ')' : '') + '</div>' +
          (aoText ? '<div style="font-size:11.5px;color:var(--text-muted)">+' + esc(aoText) + '</div>' : '') +
          '</div>' +
        '</div>' +
        '<span class="mono" style="font-weight:600">' + esc(money((Number(c.unitPrice || 0) + (c.addOns || []).reduce(function (s,a){return s+Number(a.price||0);},0)) * c.qty)) + '</span>' +
      '</div>';
    }).join('');

    return '<div class="banner amber">' +
      '<span class="status-dot amber" style="margin-top:6px;flex-shrink:0"></span>' +
      '<div><p class="banner-title">Waiting for waiter to verify...</p>' +
      '<p class="banner-sub">Keep this screen open. Once scanned and confirmed, your phone unlocks live KOT tracking and self-ordering automatically.</p></div>' +
      '</div>' +
      '<div class="qr-stage">' +
        '<div class="badge brand mono">TABLE ' + esc(sess.tableCode || state.table.code || TABLE_KEY) + '</div>' +
        '<div id="qrSvgMount" class="qr-box" aria-label="Waiter verification QR code"></div>' +
        '<div><div style="font-size:11.5px;color:var(--text-muted);font-weight:700;text-transform:uppercase;letter-spacing:0.6px;margin-bottom:4px">Session ID</div>' +
        '<div class="session-code-box mono">' + esc(sess.sessionId) + '</div></div>' +
        '<div style="display:flex;gap:8px;width:100%;flex-wrap:wrap">' +
          '<button type="button" class="btn btn-outline" style="flex:1" data-action="check-status" ' + (state.checkingStatus ? 'disabled aria-busy="true"' : '') + '>' + (state.checkingStatus ? '<span class="pg-spin" aria-hidden="true"></span>Checking...' : ICONS.refresh + 'Check Status') + '</button>' +
          '<button type="button" class="btn btn-ghost" style="flex:1" data-action="edit-new-cart">Start New Cart</button>' +
        '</div>' +
      '</div>' +
      '<div class="card">' +
        '<h3 style="margin:0 0 10px;font-size:15px">Order Summary</h3>' +
        '<div style="display:flex;flex-direction:column;gap:8px">' + linesHtml + '</div>' +
        (sess.customerNote ? '<div class="cart-item-note" style="margin-top:10px">Table note: ' + esc(sess.customerNote) + '</div>' : '') +
        '<div class="summary-row total" style="margin-top:12px"><span>Estimated Total (incl. GST)</span><span class="mono">' + esc(money(sess.estimatedTotal || totals.total)) + '</span></div>' +
      '</div>';
  }

  function renderQrSvgIntoStage() {
    var mount = document.getElementById('qrSvgMount');
    if (!mount || !state.session) return;
    var payload = state.session.qrPayload || buildCartQrPayload(state.session);
    if (window.PlateGridQR && typeof window.PlateGridQR.renderSvg === 'function') {
      try {
        mount.innerHTML = window.PlateGridQR.renderSvg(payload, { size: 260, margin: 4, dark: '#0A120E', light: '#FFFFFF' });
        return;
      } catch (e) {
        mount.innerHTML = '<div style="padding:18px;color:var(--danger-red);font-size:13px">Could not render QR: ' + esc(e.message || e) + '</div>';
        return;
      }
    }
    mount.innerHTML = '<div style="padding:18px;color:var(--text-muted);font-size:13px">QR generator loading... tap Check Status or reload.</div>';
  }

  function renderActiveSessionView() {
    var sess = state.session;
    var canSelfOrder = isVerifiedMode() && state.restaurant.enableCustomerSelfOrder !== false;
    var allLines = [];
    for (var i = 0; i < state.kots.length; i++) {
      if (state.kots[i].status !== 'voided') {
        allLines = allLines.concat(state.kots[i].items || []);
      }
    }
    var totals = computeCartTotals(allLines);

    var banner = '<div class="banner ' + (isBillingMode() ? 'amber' : 'teal') + '">' +
      '<div style="color:' + (isBillingMode() ? 'var(--accent-secondary)' : 'var(--accent-primary)') + ';flex-shrink:0">' + ICONS.check + '</div>' +
      '<div style="flex:1">' +
        '<p class="banner-title">' + (isBillingMode() ? 'Bill Printed — Awaiting Settlement' : 'Session Active (Verified)') + '</p>' +
        '<p class="banner-sub">Table <span class="mono" style="font-weight:700">' + esc(sess.tableCode || state.table.code) + '</span> · ID <span class="mono" style="font-weight:700">' + esc(sess.sessionId) + '</span></p>' +
      '</div>' +
      '<button type="button" class="icon-btn" data-action="check-status" aria-label="Refresh status" ' + (state.checkingStatus ? 'disabled aria-busy="true"' : '') + '>' + (state.checkingStatus ? '<span class="pg-spin" aria-hidden="true"></span>' : ICONS.refresh) + '</button>' +
      '</div>';

    var orderMore = canSelfOrder
      ? '<button type="button" class="btn btn-primary btn-block" data-action="order-more">' + ICONS.plus + 'Order More / Add-On Items</button>'
      : '<div class="card" style="font-size:13px;color:var(--text-muted)">' +
          (isBillingMode()
            ? 'Your bill has been printed. Please ask your waiter if you wish to add more items.'
            : 'Self-ordering is paused. Please call your waiter to add items.') +
        '</div>';

    var kotHtml = '';
    if (!state.kots.length) {
      kotHtml = '<div class="card empty"><p style="margin:0;font-weight:700;color:var(--text-primary)">Preparing your kitchen ticket...</p>' +
        '<p style="margin:4px 0 0;font-size:12.5px">Your orders will appear here live as soon as the kitchen receives them.</p></div>';
    } else {
      kotHtml = state.kots.map(renderKotCard).join('');
    }

    var billCard = allLines.length
      ? '<div class="card">' +
          '<div class="summary-row"><span>Running Subtotal</span><span class="mono">' + esc(money(totals.subtotal)) + '</span></div>' +
          '<div class="summary-row"><span>Estimated GST</span><span class="mono">' + esc(money(totals.tax)) + '</span></div>' +
          '<div class="summary-row total"><span>Current Bill Estimate</span><span class="mono">' + esc(money(totals.total)) + '</span></div>' +
        '</div>'
      : '';

    return banner + orderMore +
      '<h3 class="menu-section-title" style="margin-top:4px">Live KOT Tracker</h3>' +
      kotHtml + billCard;
  }

  function renderKotCard(kot) {
    var st = kot.status || 'newOrder';
    var badgeCls = st === 'ready' || st === 'served' ? 'teal' : (st === 'preparing' ? 'amber' : (st === 'voided' ? 'crimson' : 'brand'));
    var stLabel = st === 'newOrder' ? 'New' : (st === 'preparing' ? 'Preparing' : (st === 'ready' ? 'Ready' : (st === 'served' ? 'Served' : 'Voided')));
    var srcLabel = kot.source === 'customerSelfOrder' ? 'Self-Order' : 'Waiter';
    var stepIdx = st === 'newOrder' ? 0 : (st === 'preparing' ? 1 : (st === 'ready' ? 2 : (st === 'served' ? 3 : -1)));

    var stepNames = ['Sent', 'Preparing', 'Ready', 'Served'];
    var prog = stepIdx >= 0
      ? '<div class="progress-wrap"><div class="progress-bar">' + [0,1,2,3].map(function (i) {
          var cls = i < stepIdx ? 'done' : (i === stepIdx ? (st === 'served' || st === 'ready' ? 'done' : 'active') : '');
          return '<div class="progress-seg ' + cls + '"></div>';
        }).join('') + '</div><div class="progress-labels">' + [0,1,2,3].map(function (i) {
          var lCls = i < stepIdx ? 'done' : (i === stepIdx ? (st === 'served' || st === 'ready' ? 'done' : 'active') : '');
          return '<span class="progress-step-label ' + lCls + '"><span class="progress-node"></span>' + stepNames[i] + '</span>';
        }).join('') + '</div></div>'
      : '';

    var lines = (kot.items || []).map(function (it) {
      var ao = (it.addOns || []).map(function (a) { return a.name; }).join(', ');
      return '<div class="kot-line">' +
        '<div class="kot-line-left">' +
          '<span class="diet ' + safeDiet(it.dietaryType) + '"></span>' +
          '<span class="kot-qty mono">' + esc(it.qty) + '×</span>' +
          '<span>' + esc(it.name) + (it.variantName ? ' (' + esc(it.variantName) + ')' : '') + (ao ? ' · +' + esc(ao) : '') + '</span>' +
        '</div>' +
        (it.isDone ? '<span class="badge teal">Done</span>' : '') +
      '</div>';
    }).join('');

    return '<div class="kot-card">' +
      '<div class="kot-head">' +
        '<div style="display:flex;align-items:center;gap:8px">' +
          '<strong class="mono" style="font-size:14px">' + esc(kot.kotNumber || 'KOT') + '</strong>' +
          '<span class="badge">' + esc(srcLabel) + '</span>' +
        '</div>' +
        '<span class="badge ' + badgeCls + '">' + esc(stLabel) + '</span>' +
      '</div>' +
      '<div class="kot-body">' + lines +
        (kot.notes ? '<div class="cart-item-note">Note: ' + esc(kot.notes) + '</div>' : '') +
        prog +
      '</div>' +
    '</div>';
  }

  function renderClosedView() {
    var sum = state.closedSummary || { sessionId: '', tableCode: state.table.code || TABLE_KEY, reason: 'Session closed.', lines: [], totals: { subtotal: 0, tax: 0, total: 0 } };
    var linesHtml = (sum.lines || []).map(function (it) {
      var addOnSum = (it.addOns || []).reduce(function (s, a) { return s + Number(a.price || 0); }, 0);
      return '<div class="kot-line">' +
        '<div class="kot-line-left"><span class="kot-qty mono">' + esc(it.qty) + '×</span><span>' + esc(it.name) + (it.variantName ? ' (' + esc(it.variantName) + ')' : '') + '</span></div>' +
        '<span class="mono">' + esc(money((Number(it.unitPrice || 0) + addOnSum) * Number(it.qty || 1))) + '</span>' +
      '</div>';
    }).join('');

    return '<div class="card-dark" style="text-align:center;padding:28px 20px">' +
      '<div style="width:56px;height:56px;border-radius:999px;background:var(--accent-primary-tint);border:1px solid var(--accent-primary-border);color:var(--accent-primary);display:inline-flex;align-items:center;justify-content:center;margin-bottom:12px">' + ICONS.receipt + '</div>' +
      '<h2 style="margin:0 0 6px;font-size:22px;color:var(--text-primary)">Session Closed — Thank You!</h2>' +
      '<p style="margin:0;color:var(--text-muted);font-size:13.5px">' + esc(sum.reason) + '</p>' +
      (sum.sessionId ? '<div class="badge" style="margin-top:12px;background:var(--bg-elevated);border-color:var(--border-subtle);color:var(--text-primary)" ><span class="mono">Table ' + esc(sum.tableCode) + ' · ' + esc(sum.sessionId) + '</span></div>' : '') +
      '</div>' +
      (linesHtml ? '<div class="card"><h3 style="margin:0 0 10px;font-size:15px">Order Summary</h3>' +
        '<div style="display:flex;flex-direction:column;gap:8px">' + linesHtml + '</div>' +
        '<div class="summary-row" style="margin-top:10px"><span>Subtotal</span><span class="mono">' + esc(money(sum.totals.subtotal)) + '</span></div>' +
        '<div class="summary-row"><span>Estimated GST</span><span class="mono">' + esc(money(sum.totals.tax)) + '</span></div>' +
        '<div class="summary-row total"><span>Total</span><span class="mono">' + esc(money(sum.totals.total)) + '</span></div>' +
      '</div>' : '') +
      '<button type="button" class="btn btn-primary btn-block" data-action="start-fresh">Start Fresh Browse</button>';
  }

  function renderStickyCartBar() {
    var wrap = document.getElementById('cartBarWrap');
    var totals = computeCartTotals(state.cart);
    var prevCount = state.lastCartCount || 0;
    state.lastCartCount = totals.count;
    if (state.view !== 'browse' || totals.count === 0) {
      wrap.classList.add('hidden');
      wrap.classList.remove('pop-in');
      wrap.innerHTML = '';
      return;
    }
    var isAddOn = isVerifiedMode();
    wrap.classList.remove('hidden');
    wrap.classList.toggle('pop-in', prevCount === 0);
    var pillBump = totals.count > prevCount && prevCount > 0 ? ' bump' : '';
    wrap.innerHTML = '<button type="button" class="cart-bar-btn ' + (isAddOn ? 'teal' : '') + '" data-action="go-cart">' +
      '<div style="display:flex;align-items:center;gap:10px">' +
        '<span class="cart-count-pill mono' + pillBump + '">' + totals.count + '</span>' +
        '<span>' + (isAddOn ? 'View Add-On / Place Order' : 'View Cart / Place Order') + '</span>' +
      '</div>' +
      '<div style="display:flex;align-items:center;gap:6px">' +
        '<span class="mono">' + esc(money(totals.total)) + '</span>' + ICONS.chevron +
      '</div>' +
    '</button>';
    var btn = wrap.querySelector('[data-action="go-cart"]');
    if (btn) btn.addEventListener('click', function () { state.view = 'cart'; render(); window.scrollTo(0, 0); });
  }

  function renderModal() {
    var root = document.getElementById('modalRoot');
    var item = state.modalItem;
    var draft = state.modalDraft;
    if (!item || !draft) { root.innerHTML = ''; return; }

    var unitPlusAddOns = Number(draft.unitPrice || 0) + draft.addOns.reduce(function (s, a) { return s + Number(a.price || 0); }, 0);
    var total = unitPlusAddOns * draft.qty;

    var variantsHtml = (item.variants && item.variants.length)
      ? '<div class="option-group"><div class="option-label">Choose Portion / Variant</div>' +
          item.variants.map(function (v) {
            var sel = draft.variantName === v.name;
            return '<label class="option-row ' + (sel ? 'selected' : '') + '">' +
              '<span style="display:flex;align-items:center;gap:10px"><input type="radio" name="pg_variant" value="' + esc(v.name) + '" ' + (sel ? 'checked' : '') + '><span>' + esc(v.name) + '</span></span>' +
              '<strong class="mono">' + esc(money(v.price)) + '</strong>' +
            '</label>';
          }).join('') +
        '</div>'
      : '';

    var addOnsHtml = (item.addOns && item.addOns.length)
      ? '<div class="option-group"><div class="option-label">Add-Ons (Optional)</div>' +
          item.addOns.map(function (a) {
            var sel = draft.addOns.some(function (x) { return x.name === a.name; });
            return '<label class="option-row ' + (sel ? 'selected' : '') + '">' +
              '<span style="display:flex;align-items:center;gap:10px"><input type="checkbox" data-addon="' + esc(a.name) + '" data-price="' + esc(a.price) + '" ' + (sel ? 'checked' : '') + '><span>' + esc(a.name) + '</span></span>' +
              '<span class="mono">+' + esc(money(a.price)) + '</span>' +
            '</label>';
          }).join('') +
        '</div>'
      : '';

    root.innerHTML = '<div class="overlay" id="modalOverlay">' +
      '<div class="sheet" role="dialog" aria-modal="true">' +
        '<div class="sheet-head">' +
          '<div>' +
            '<div style="display:flex;align-items:center;gap:6px;margin-bottom:4px"><span class="diet ' + safeDiet(item.dietaryType) + '"></span><span style="font-size:12px;color:var(--text-muted)">' + esc(item.prepTimeMinutes || 12) + ' min prep</span></div>' +
            '<h3 style="margin:0;font-size:18px;font-weight:700">' + esc(item.name) + '</h3>' +
            (item.description ? '<p style="margin:4px 0 0;font-size:12.5px;color:var(--text-muted)">' + esc(item.description) + '</p>' : '') +
          '</div>' +
          '<button type="button" class="icon-btn" id="modalCloseBtn" aria-label="Close">' + ICONS.x + '</button>' +
        '</div>' +
        variantsHtml + addOnsHtml +
        '<div class="option-group">' +
          '<div class="option-label">Item Note (Optional)</div>' +
          '<input id="modalNoteInput" class="note-input" style="min-height:48px" type="text" placeholder="e.g., No onion, extra crispy..." value="' + esc(draft.notes) + '">' +
        '</div>' +
        '<div style="display:flex;gap:12px;align-items:center;margin-top:16px">' +
          '<div class="stepper">' +
            '<button type="button" id="modalMinus" aria-label="Decrease">' + ICONS.minus + '</button>' +
            '<span class="mono">' + draft.qty + '</span>' +
            '<button type="button" id="modalPlus" aria-label="Increase">' + ICONS.plus + '</button>' +
          '</div>' +
          '<button type="button" class="btn btn-primary" style="flex:1" id="modalConfirmBtn">Add Item · <span class="mono">' + esc(money(total)) + '</span></button>' +
        '</div>' +
      '</div>' +
    '</div>';

    document.getElementById('modalOverlay').addEventListener('click', function (e) {
      if (e.target.id === 'modalOverlay') closeModal();
    });
    document.getElementById('modalCloseBtn').addEventListener('click', closeModal);
    document.getElementById('modalMinus').addEventListener('click', function () {
      if (draft.qty > 1) { draft.qty--; renderModal(); }
    });
    document.getElementById('modalPlus').addEventListener('click', function () {
      draft.qty++; renderModal();
    });
    document.getElementById('modalNoteInput').addEventListener('input', function (e) {
      draft.notes = e.target.value;
    });
    document.getElementById('modalConfirmBtn').addEventListener('click', confirmModalAdd);

    var radios = root.querySelectorAll('input[name="pg_variant"]');
    radios.forEach(function (r) {
      r.addEventListener('change', function () {
        var found = item.variants.find(function (v) { return v.name === r.value; });
        if (found) {
          draft.variantName = found.name;
          draft.unitPrice = Number(found.price || 0);
          renderModal();
        }
      });
    });

    var checks = root.querySelectorAll('input[data-addon]');
    checks.forEach(function (cb) {
      cb.addEventListener('change', function () {
        var name = cb.getAttribute('data-addon');
        var price = Number(cb.getAttribute('data-price') || 0);
        if (cb.checked) {
          if (!draft.addOns.some(function (x) { return x.name === name; })) {
            draft.addOns.push({ name: name, price: price });
          }
        } else {
          draft.addOns = draft.addOns.filter(function (x) { return x.name !== name; });
        }
        renderModal();
      });
    });
  }

  function bindMenuItemEvents(container) {
    if (!container) return;
    container.querySelectorAll('[data-add-item]').forEach(function (el) {
      el.addEventListener('click', function () {
        addSimpleOrOpenModal(el.getAttribute('data-add-item'));
      });
    });
    container.querySelectorAll('[data-qty-item]').forEach(function (el) {
      el.addEventListener('click', function () {
        changeSimpleQty(el.getAttribute('data-qty-item'), Number(el.getAttribute('data-delta')));
      });
    });
  }

  function bindViewEvents() {
    var root = document.getElementById('appRoot');
    var search = document.getElementById('searchInput');
    if (search) {
      search.addEventListener('input', function (e) {
        state.search = e.target.value;
        var clearBtn = document.getElementById('searchClearBtn');
        if (clearBtn) {
          if (state.search) clearBtn.classList.remove('hidden');
          else clearBtn.classList.add('hidden');
        }
        var listBox = document.getElementById('menuListContainer');
        if (listBox) {
          listBox.innerHTML = renderMenuListHtml();
          bindMenuItemEvents(listBox);
        }
      });
    }

    root.querySelectorAll('[data-diet]').forEach(function (el) {
      el.addEventListener('click', function () {
        state.dietFilter = el.getAttribute('data-diet');
        render();
      });
    });
    root.querySelectorAll('[data-cat]').forEach(function (el) {
      el.addEventListener('click', function () {
        state.categoryId = el.getAttribute('data-cat');
        render();
      });
    });
    bindMenuItemEvents(root);
    root.querySelectorAll('[data-qty-key]').forEach(function (el) {
      el.addEventListener('click', function () {
        changeCartKeyQty(el.getAttribute('data-qty-key'), Number(el.getAttribute('data-delta')));
      });
    });

    var noteEl = document.getElementById('tableNoteInput');
    if (noteEl) {
      noteEl.addEventListener('input', function (e) { state.customerNote = e.target.value; });
    }
    var submitBtn = document.getElementById('submitCartBtn');
    if (submitBtn) {
      submitBtn.addEventListener('click', function () {
        if (isVerifiedMode()) submitSelfOrder(); else submitDraftCart();
      });
    }

    root.querySelectorAll('[data-action]').forEach(function (el) {
      el.addEventListener('click', function () {
        var act = el.getAttribute('data-action');
        if (act === 'clear-search') { state.search = ''; render(); }
        else if (act === 'go-browse' || act === 'order-more') { state.view = 'browse'; render(); window.scrollTo(0, 0); }
        else if (act === 'go-qr') { state.view = 'qr'; render(); window.scrollTo(0, 0); }
        else if (act === 'check-status') {
          if (state.checkingStatus) return;
          state.checkingStatus = true;
          render();
          toast('Checking status...');
          var finishStatus = function () {
            state.checkingStatus = false;
            render();
          };
          pollSessionStatus().then(finishStatus, finishStatus);
        }
        else if (act === 'edit-new-cart') {
          clearStoredSession();
          stopPolling();
          state.session = null;
          state.kots = [];
          state.view = 'browse';
          render();
        } else if (act === 'start-fresh') {
          clearStoredSession();
          state.session = null;
          state.closedSummary = null;
          state.kots = [];
          state.cart = [];
          state.customerNote = '';
          state.view = 'browse';
          fetchTableMenu();
          connectWs();
          render();
        }
      });
    });
  }

  // Global static controls
  document.getElementById('netRetryBtn').addEventListener('click', function () {
    if (state.retryingNet) return;
    state.retryingNet = true;
    var retryBtn = document.getElementById('netRetryBtn');
    if (retryBtn) {
      retryBtn.disabled = true;
      retryBtn.innerHTML = '<span class="pg-spin" aria-hidden="true"></span>Retrying...';
    }
    var p1 = fetchTableMenu();
    var p2 = (state.session && state.session.token) ? pollSessionStatus() : Promise.resolve(false);
    connectWs();
    var finishRetry = function () {
      state.retryingNet = false;
      var btn = document.getElementById('netRetryBtn');
      if (btn) {
        btn.disabled = false;
        btn.textContent = 'Retry';
      }
    };
    Promise.all([p1, p2]).then(finishRetry, finishRetry);
  });
  document.getElementById('viewTrackerBtn').addEventListener('click', function () {
    state.view = 'active';
    render();
    window.scrollTo(0, 0);
  });

  // --- Theme Switching with CSS View Transitions Circular Reveal ---
  var THEME_STORAGE_KEY = 'pg_customer_theme';
  function getCurrentTheme() {
    return document.documentElement.getAttribute('data-theme') === 'light' ? 'light' : 'dark';
  }
  function applyTheme(theme, persist) {
    var resolved = theme === 'light' ? 'light' : 'dark';
    document.documentElement.setAttribute('data-theme', resolved);
    var meta = document.getElementById('pgThemeColorMeta');
    if (meta) meta.setAttribute('content', resolved === 'light' ? '#F6F9F6' : '#0A120E');
    var btn = document.getElementById('themeToggleBtn');
    if (btn) {
      var label = resolved === 'dark' ? 'Switch to Light Mode' : 'Switch to Dark Mode';
      btn.setAttribute('aria-label', label);
      btn.setAttribute('title', label);
      btn.innerHTML = resolved === 'dark' ? ICONS.sun : ICONS.moon;
    }
    if (persist) {
      try { window.localStorage.setItem(THEME_STORAGE_KEY, resolved); } catch (_) {}
    }
  }
  function spawnWebWaveRing(x, y, endRadius) {
    if (!document.body || typeof document.body.animate !== 'function') return;
    var ring = document.createElement('div');
    ring.className = 'pg-theme-wave-ring';
    var size = Math.max(2, endRadius * 2);
    ring.style.left = x + 'px';
    ring.style.top = y + 'px';
    ring.style.width = size + 'px';
    ring.style.height = size + 'px';
    document.body.appendChild(ring);
    var anim = ring.animate(
      [
        { transform: 'translate(-50%, -50%) scale(0) rotate(0deg)', borderRadius: '44% 56% 52% 48% / 48% 44% 56% 52%', opacity: 0 },
        { transform: 'translate(-50%, -50%) scale(0.36) rotate(14deg)', borderRadius: '56% 44% 46% 54% / 42% 58% 44% 56%', opacity: 0.84, offset: 0.32 },
        { transform: 'translate(-50%, -50%) scale(0.72) rotate(-10deg)', borderRadius: '47% 53% 58% 42% / 55% 45% 52% 48%', opacity: 0.48, offset: 0.72 },
        { transform: 'translate(-50%, -50%) scale(1.05) rotate(0deg)', borderRadius: '50%', opacity: 0 }
      ],
      { duration: 920, easing: 'cubic-bezier(0.25, 0.1, 0.20, 1)' }
    );
    var cleanup = function () { if (ring.parentNode) ring.parentNode.removeChild(ring); };
    if (anim && anim.finished) anim.finished.then(cleanup, cleanup);
    else setTimeout(cleanup, 960);
  }
  function buildLiquidPolygonFrames(x, y, endRadius, seed) {
    var steps = 18;
    var samples = 48;
    var frames = [];
    var phase = (seed || 0) * 1.37;
    for (var s = 0; s <= steps; s++) {
      var t = s / steps;
      var eased = t < 0.5 ? 2 * t * t : 1 - Math.pow(-2 * t + 2, 2) / 2;
      var baseR = (endRadius * 1.05) * eased;
      var env = Math.sin(t * Math.PI);
      var amp = Math.min(baseR * 0.26, 56 + endRadius * 0.055) * env;
      var pts = [];
      for (var i = 0; i < samples; i++) {
        var theta = (i / samples) * Math.PI * 2;
        var wave = 0.55 * Math.sin(3 * theta + t * 2.6 + phase) +
          0.30 * Math.cos(4 * theta - t * 3.8 + phase * 1.3) +
          0.15 * Math.sin(6 * theta + t * 5.1 - phase * 0.6);
        var r = Math.max(0, baseR + amp * wave);
        pts.push((x + r * Math.cos(theta)).toFixed(1) + 'px ' + (y + r * Math.sin(theta)).toFixed(1) + 'px');
      }
      frames.push('polygon(' + pts.join(',') + ')');
    }
    return frames;
  }
  var webWaveSeed = 0;
  function toggleThemeWithReveal(triggerEl) {
    if (state.themeTransitioning) return;
    var nextTheme = getCurrentTheme() === 'dark' ? 'light' : 'dark';
    var reduced = window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (reduced || typeof document.startViewTransition !== 'function') {
      applyTheme(nextTheme, true);
      return;
    }
    var rect = triggerEl && triggerEl.getBoundingClientRect ? triggerEl.getBoundingClientRect() : null;
    var x = rect ? (rect.left + rect.width / 2) : (window.innerWidth / 2);
    var y = rect ? (rect.top + rect.height / 2) : (window.innerHeight / 2);
    var endRadius = Math.hypot(Math.max(x, window.innerWidth - x), Math.max(y, window.innerHeight - y));
    webWaveSeed = (webWaveSeed + 1) % 16;
    var liquidFrames = buildLiquidPolygonFrames(x, y, endRadius, webWaveSeed);
    state.themeTransitioning = true;
    var transition;
    try {
      transition = document.startViewTransition(function () {
        applyTheme(nextTheme, true);
      });
    } catch (_) {
      state.themeTransitioning = false;
      applyTheme(nextTheme, true);
      return;
    }
    var unlock = function () { state.themeTransitioning = false; };
    if (transition && transition.ready && typeof transition.ready.then === 'function') {
      transition.ready.then(function () {
        try {
          document.documentElement.animate(
            { clipPath: liquidFrames },
            {
              duration: 920,
              easing: 'linear',
              pseudoElement: '::view-transition-new(root)'
            }
          );
          spawnWebWaveRing(x, y, endRadius);
        } catch (_) {}
      }, function () {});
    }
    if (transition && transition.finished && typeof transition.finished.then === 'function') {
      transition.finished.then(unlock, unlock);
    } else {
      setTimeout(unlock, 960);
    }
  }
  var themeToggleBtn = document.getElementById('themeToggleBtn');
  if (themeToggleBtn) {
    themeToggleBtn.addEventListener('click', function () {
      toggleThemeWithReveal(themeToggleBtn);
    });
  }
  applyTheme(getCurrentTheme(), false);

  // --- Boot Sequence ---
  var stored = loadStoredSession();
  if (stored) {
    state.session = stored;
    if (stored.status === 'waiterVerified' || stored.status === 'billing') {
      state.view = 'active';
    } else if (stored.status === 'draftQr') {
      state.view = 'qr';
    }
    startPolling();
    pollSessionStatus();
  }
  render();
  fetchTableMenu();
  connectWs();
})();
</script>
</body>
</html>''';
  }

  static String _escapeHtml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&#39;');
  }

  static String _escapeJsonForScript(Object? value) {
    return jsonEncode(value)
        .replaceAll('<', r'\u003c')
        .replaceAll('>', r'\u003e')
        .replaceAll('&', r'\u0026')
        .replaceAll('\u2028', r'\u2028')
        .replaceAll('\u2029', r'\u2029');
  }
}
