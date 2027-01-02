(function () {
  'use strict';

  var UNDO_WINDOW_MS = 7000;
  var THEME_STORAGE_KEY = 'pg_customer_theme';
  var PREP_TAG_OPTIONS = ['Jain', 'Swaminarayan', 'No Onion/Garlic', 'Less Spicy', 'Extra Spicy'];
  var BEVERAGE_TAG_OPTIONS = ['Less Sugar', 'No Sugar', 'Less Ice', 'No Ice'];

  var APP_CONFIG = {
    apiBaseUrl: '',
    restaurantSlug: '',
    brandName: '',
    footerNote: 'Live menu powered by Dawatos'
  };

  var ICONS = {
    search:
      '<svg class="search-icon" width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/></svg>',
    x:
      '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M18 6 6 18"/><path d="m6 6 12 12"/></svg>',
    plus:
      '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>',
    minus:
      '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M5 12h14"/></svg>',
    trash:
      '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 6h18"/><path d="M19 6v14c0 1-1 2-2 2H7c-1 0-2-1-2-2V6"/><path d="M8 6V4c0-1 1-2 2-2h4c1 0 2 1 2 2v2"/></svg>',
    clock:
      '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><path d="M12 6v6l4 2"/></svg>',
    bag:
      '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4Z"/><path d="M3 6h18"/><path d="M16 10a4 4 0 0 1-8 0"/></svg>',
    check:
      '<svg width="19" height="19" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="m20 6-11 11-5-5"/></svg>',
    checkCircle:
      '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="M22 11.08V12a10 10 0 1 1-5.93-9.14"/><path d="m9 11 3 3L22 4"/></svg>',
    bell:
      '<svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/></svg>',
    qr:
      '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><rect width="5" height="5" x="3" y="3" rx="1"/><rect width="5" height="5" x="16" y="3" rx="1"/><rect width="5" height="5" x="3" y="16" rx="1"/><path d="M21 16h-3a2 2 0 0 0-2 2v3"/><path d="M21 21v.01"/><path d="M12 7v3a2 2 0 0 1-2 2H7"/><path d="M3 12h.01"/><path d="M12 3h.01"/><path d="M12 16v.01"/><path d="M16 12h1"/><path d="M21 12v.01"/><path d="M12 21v-1"/></svg>',
    calendarCheck:
      '<svg width="32" height="32" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><rect width="18" height="18" x="3" y="4" rx="2" ry="2"/><line x1="16" x2="16" y1="2" y2="6"/><line x1="8" x2="8" y1="2" y2="6"/><line x1="3" x2="21" y1="10" y2="10"/><path d="m9 16 2 2 4-4"/></svg>',
    lock:
      '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="18" height="11" x="3" y="11" rx="2" ry="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>',
    warn:
      '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m10.29 3.86-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0Z"/><path d="M12 9v4"/><path d="M12 17h.01"/></svg>',
    back:
      '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m15 18-6-6 6-6"/></svg>',
    refresh:
      '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M21 12a9 9 0 1 1-9-9c2.52 0 4.93 1 6.74 2.74L21 8"/><path d="M21 3v5h-5"/></svg>',
    receipt:
      '<svg width="24" height="24" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 2v20l2-1 2 1 2-1 2 1 2-1 2 1 2-1 2 1V2l-2 1-2-1-2 1-2-1-2 1-2-1-2 1Z"/><path d="M8 7h8"/><path d="M8 11h8"/><path d="M8 15h5"/></svg>',
    chevron:
      '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="m9 18 6-6-6-6"/></svg>',
    sun:
      '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2"/><path d="M12 20v2"/><path d="m4.93 4.93 1.41 1.41"/><path d="m17.66 17.66 1.41 1.41"/><path d="M2 12h2"/><path d="M20 12h2"/><path d="m6.34 17.66-1.41 1.41"/><path d="m19.07 4.93-1.41 1.41"/></svg>',
    moon:
      '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"/></svg>'
  };

  var DEFAULT_BRAND_SVG =
    '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"><path d="M3 2v7c0 1.1.9 2 2 2h4a2 2 0 0 0 2-2V2"/><path d="M7 2v20"/><path d="M21 15V2a5 5 0 0 0-5 5v6c0 1.1.9 2 2 2h3Zm0 0v7"/></svg>';
  var lastRenderedLogo = '';

  function esc(val) {
    return String(val == null ? '' : val)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  function safeDiet(t) {
    if (t === 'nonVeg' || t === 'egg' || t === 'veg') return t;
    return 'veg';
  }

  function generateUuidV4() {
    if (window.crypto && typeof window.crypto.randomUUID === 'function') {
      return window.crypto.randomUUID();
    }
    var bytes = new Uint8Array(16);
    if (window.crypto && typeof window.crypto.getRandomValues === 'function') {
      window.crypto.getRandomValues(bytes);
    } else {
      for (var i = 0; i < 16; i++) bytes[i] = Math.floor(Math.random() * 256);
    }
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    var hex = '';
    for (var j = 0; j < 16; j++) hex += bytes[j].toString(16).padStart(2, '0');
    return (
      hex.slice(0, 8) +
      '-' +
      hex.slice(8, 12) +
      '-' +
      hex.slice(12, 16) +
      '-' +
      hex.slice(16, 20) +
      '-' +
      hex.slice(20)
    );
  }

  function generateOrderRef() {
    var n = Math.floor(1000 + Math.random() * 9000);
    return 'ORD-' + n;
  }

  function prepTagMetaForMenuItem(menuItemId) {
    var menuItem = state.items.find(function (m) {
      return m.id === menuItemId;
    });
    var cat = menuItem
      ? state.categories.find(function (c) {
          return c.id === menuItem.category_id;
        })
      : null;
    var isDrink =
      cat && /beverage|drink|bar|coffee|tea|mocktail|shake|juice/i.test(String(cat.name || ''));
    return {
      isBeverage: Boolean(isDrink),
      label: isDrink ? 'Drink Preferences' : 'Dietary / Prep Preferences',
      options: isDrink ? BEVERAGE_TAG_OPTIONS : PREP_TAG_OPTIONS
    };
  }

  function parseTableRoute(defaultSlug) {
    var m = window.location.pathname.match(/^\/r\/([^/]+)\/t\/([^/]+)\/?$/i);
    if (m) {
      return {
        mode: 'path',
        slug: decodeURIComponent(m[1]).trim().toLowerCase(),
        tableCode: decodeURIComponent(m[2]).trim()
      };
    }
    try {
      var params = new URLSearchParams(window.location.search || '');
      var qSlug = (params.get('r') || defaultSlug || '').trim().toLowerCase();
      var qTable = (params.get('t') || params.get('table') || '').trim();
      if (qSlug && qTable) {
        return { mode: 'query', slug: qSlug, tableCode: qTable };
      }
    } catch (_) {}
    return { mode: 'path', slug: '', tableCode: '' };
  }

  function sigStorageKey(route) {
    return 'pg_tbl_sig::' + (route.slug || 'default') + '::' + (route.tableCode || 'tbl').toLowerCase();
  }

  function guestTokenStorageKey(route) {
    return 'pg_guest_tok::' + (route.slug || 'default') + '::' + (route.tableCode || 'tbl').toLowerCase();
  }

  function captureAndStripQuerySig(route) {
    var sig = '';
    try {
      var params = new URLSearchParams(window.location.search || '');
      sig = (params.get('sig') || '').trim();
      if (sig && route.slug && route.tableCode) {
        try {
          window.sessionStorage.setItem(sigStorageKey(route), sig);
        } catch (_) {}
      }
      if (!sig && route.slug && route.tableCode) {
        try {
          sig = (window.sessionStorage.getItem(sigStorageKey(route)) || '').trim();
        } catch (_) {}
      }
      var changed = false;
      if (params.has('sig')) {
        params.delete('sig');
        changed = true;
      }
      if (params.has('token')) {
        params.delete('token');
        changed = true;
      }
      if (route.mode === 'path' && params.has('t')) {
        params.delete('t');
        changed = true;
      }
      if (changed) {
        var qs = params.toString();
        var cleanUrl =
          window.location.pathname + (qs ? '?' + qs : '') + (window.location.hash || '');
        if (window.history && typeof window.history.replaceState === 'function') {
          window.history.replaceState(null, '', cleanUrl);
        }
      }
    } catch (_) {}
    return sig;
  }

  var ROUTE = parseTableRoute('');
  var TABLE_SIG = '';
  var CART_STORAGE_KEY =
    'pg_guest_cart::' + (ROUTE.slug || 'default') + '::' + (ROUTE.tableCode || 'tbl').toLowerCase();

  function getApiBaseUrl() {
    return String(APP_CONFIG.apiBaseUrl || '').trim().replace(/\/+$/, '');
  }

  function apiUrl(path) {
    return getApiBaseUrl() + path;
  }

  function isCrossOriginApi() {
    var base = getApiBaseUrl();
    if (!base) return false;
    try {
      return new URL(base, window.location.origin).origin !== window.location.origin;
    } catch (_) {
      return false;
    }
  }

  function fetchCredentials() {
    return isCrossOriginApi() ? 'omit' : 'same-origin';
  }

  function getGuestToken() {
    try {
      return (window.sessionStorage.getItem(guestTokenStorageKey(ROUTE)) || '').trim();
    } catch (_) {
      return '';
    }
  }

  function setGuestToken(tok) {
    if (!tok) return;
    try {
      window.sessionStorage.setItem(guestTokenStorageKey(ROUTE), String(tok).trim());
    } catch (_) {}
  }

  function clearGuestToken() {
    try {
      window.sessionStorage.removeItem(guestTokenStorageKey(ROUTE));
    } catch (_) {}
  }

  function publicHeaders(extra) {
    var h = extra ? Object.assign({}, extra) : {};
    if (TABLE_SIG) h['X-Table-Sig'] = TABLE_SIG;
    var gtok = getGuestToken();
    if (gtok) h['Authorization'] = 'Bearer ' + gtok;
    return h;
  }

  function safeLogoDataUri(raw) {
    if (typeof raw !== 'string') return '';
    var trimmed = raw.trim();
    if (!trimmed) return '';
    if (/^data:image\/(png|jpeg|jpg);base64,[A-Za-z0-9+/=]+$/i.test(trimmed)) {
      return trimmed;
    }
    var compact = trimmed.replace(/\s+/g, '');
    if (/^[A-Za-z0-9+/=]+$/.test(compact)) {
      var mime = compact.indexOf('/9j/') === 0 ? 'image/jpeg' : 'image/png';
      return 'data:' + mime + ';base64,' + compact;
    }
    return '';
  }

  var state = {
    loading: true,
    loadError: '',
    restaurant: {
      name: 'Dawatos Dining',
      tagline: '',
      logo_base64: null,
      address: '',
      phone: '',
      gstin: '',
      currency_symbol: '₹',
      gst_enabled_default: true,
      default_gst_percent: 5,
      enable_customer_self_order: true,
      require_waiter_qr_approval: false,
      high_ticket_verify_threshold: 3000
    },
    table: {
      id: '',
      code: ROUTE.tableCode || '---',
      name: '',
      zone: 'Main Hall',
      pre_booked_time: '',
      pre_booked_note: ''
    },
    tableState: 'free', // 'free' | 'preBooked' | 'open' | 'billing'
    availableTables: [],
    menuHidden: false,
    joined: false,
    sessionId: null,
    categories: [],
    items: [],
    kots: [],
    pendingOrders: [],
    view: 'browse', // 'browse' | 'cart' | 'qr' | 'active' | 'closed'
    search: '',
    dietFilter: 'all', // 'all' | 'veg' | 'nonVeg' | 'egg' | 'bestseller'
    categoryId: 'all',
    cart: [],
    customerNote: '',
    // Order QR + Call Waiter state
    activeOrderRef: '',
    activeQrPayload: '',
    activeQrSvg: '',
    qrBaselineKotIds: {},
    waiterCallState: 'idle', // 'idle' | 'calling' | 'sent' | 'offline'
    waiterCallCooldownSec: 0,
    preBookedHelpCalled: false,
    // Modals (Customize / Optional PIN / Review / Undo)
    modalType: null,
    modalItem: null,
    modalDraft: null,
    pinDigits: '',
    pinError: '',
    pinBusy: false,
    pinPendingAction: 'review',
    pendingDispatch: null,
    undoRemainingMs: UNDO_WINDOW_MS,
    undoStartedAt: 0,
    submitting: false,
    checkingStatus: false,
    retryingNet: false,
    wsConnected: false,
    offlineMsg: '',
    hasLoadedMenu: false,
    closedSummary: null,
    themeTransitioning: false
  };

  var INITIAL_RETRY_DELAYS = [2000, 4000, 6000, 8000];
  var ws = null;
  var wsRetryTimer = null;
  var wsHeartbeatTimer = null;
  var wsManualClose = false;
  var wsAttempts = 0;
  var pollTimer = null;
  var menuRetryTimer = null;
  var undoTimer = null;
  var waiterCooldownTimer = null;
  var activeToasts = [];

  // --- Cart Storage ---
  function loadCartFromStorage() {
    try {
      var raw = window.localStorage.getItem(CART_STORAGE_KEY);
      if (!raw) return;
      var parsed = JSON.parse(raw);
      if (parsed && Array.isArray(parsed.items)) state.cart = parsed.items;
      if (parsed && typeof parsed.note === 'string') state.customerNote = parsed.note;
    } catch (_) {}
  }

  function saveCartToStorage() {
    try {
      if (!state.cart.length && !state.customerNote) {
        window.localStorage.removeItem(CART_STORAGE_KEY);
        return;
      }
      window.localStorage.setItem(
        CART_STORAGE_KEY,
        JSON.stringify({ items: state.cart, note: state.customerNote })
      );
    } catch (_) {}
  }

  function clearCartStorage() {
    state.cart = [];
    state.customerNote = '';
    try {
      window.localStorage.removeItem(CART_STORAGE_KEY);
    } catch (_) {}
  }

  function transitionToLiveTracker() {
    clearCartStorage();
    state.activeOrderRef = '';
    state.activeQrPayload = '';
    state.activeQrSvg = '';
    state.qrBaselineKotIds = {};
    state.waiterCallState = 'idle';
    if (waiterCooldownTimer) {
      clearInterval(waiterCooldownTimer);
      waiterCooldownTimer = null;
    }
    state.waiterCallCooldownSec = 0;
    state.view = 'active';
    try {
      if (window.history && typeof window.history.replaceState === 'function') {
        var cleanUrl = window.location.pathname + window.location.search;
        window.history.replaceState({ view: 'active' }, '', cleanUrl);
      }
    } catch (_) {}
  }

  // --- Formatters ---
  function money(val) {
    var n = Number(val || 0);
    var sym = state.restaurant.currency_symbol || '₹';
    if (isNaN(n)) n = 0;
    return sym + (Math.abs(n % 1) < 0.005 ? n.toFixed(0) : n.toFixed(2));
  }

  function moneyExact(val) {
    var n = Number(val || 0);
    var sym = state.restaurant.currency_symbol || '₹';
    if (isNaN(n)) n = 0;
    return sym + n.toFixed(2);
  }

  function toastIconSvg(type) {
    if (type === 'success') {
      return '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><path d="m5 13 4 4L19 7"/></svg>';
    }
    if (type === 'error') {
      return '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 8v5"/><path d="M12 16h.01"/></svg>';
    }
    if (type === 'warning') return ICONS.warn;
    return '<svg width="15" height="15" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 16v-4"/><path d="M12 8h.01"/></svg>';
  }

  function dismissToastItem(entry) {
    if (!entry || entry.leaving) return;
    entry.leaving = true;
    if (entry.timer) clearTimeout(entry.timer);
    if (entry.el) entry.el.classList.add('toast-leaving');
    setTimeout(function () {
      activeToasts = activeToasts.filter(function (t) {
        return t !== entry;
      });
      if (entry.el && entry.el.parentNode) entry.el.parentNode.removeChild(entry.el);
    }, 170);
  }

  function toast(msg, opts) {
    var root = document.getElementById('toastRoot');
    if (!root) return;
    opts = opts || {};
    var type = opts.type || 'info';
    var duration = opts.duration || (type === 'error' ? 4200 : 2800);
    if (activeToasts.length >= 3) dismissToastItem(activeToasts[0]);

    var el = document.createElement('div');
    el.className = 'toast-item toast-' + type;
    el.setAttribute('role', type === 'error' ? 'alert' : 'status');
    el.innerHTML =
      '<span class="toast-icon">' + toastIconSvg(type) + '</span><span class="toast-msg"></span>';
    el.querySelector('.toast-msg').textContent = msg;

    var entry = { el: el, timer: null, leaving: false };
    el.addEventListener('click', function () {
      dismissToastItem(entry);
    });
    root.appendChild(el);
    activeToasts.push(entry);
    entry.timer = setTimeout(function () {
      dismissToastItem(entry);
    }, duration);
  }

  function setOffline(msg) {
    state.offlineMsg = msg || '';
    var banner = document.getElementById('netBanner');
    var label = document.getElementById('netBannerText');
    if (msg) {
      banner.classList.remove('hidden');
      label.textContent = msg;
    } else {
      banner.classList.add('hidden');
    }
    updateHeader();
  }

  function setColdStart(active) {
    var el = document.getElementById('coldStartBanner');
    if (!el) return;
    if (active) el.classList.remove('hidden');
    else el.classList.add('hidden');
  }

  function itemCartKey(menuItemId, variantName, addOns, notes, prepTags) {
    var ao = (addOns || [])
      .map(function (a) {
        return a.name;
      })
      .sort()
      .join('|');
    var pt = (prepTags || []).slice().sort().join(',');
    return [menuItemId, variantName || '', ao, (notes || '').trim(), pt].join('::');
  }

  function computeCartTotals(lines) {
    var subtotal = 0;
    var tax = 0;
    var count = 0;
    var gstEnabled = state.restaurant.gst_enabled_default !== false;
    for (var i = 0; i < lines.length; i++) {
      var l = lines[i];
      if (l.isVoided) continue;
      var addOnSum = (l.addOns || []).reduce(function (s, a) {
        return s + Number(a.price || 0);
      }, 0);
      var eff = Number(l.unitPrice || 0) + addOnSum;
      var lineSub = eff * Number(l.qty || 0);
      var gstPct = !gstEnabled
        ? 0
        : Number(
            l.gstPercent != null
              ? l.gstPercent
              : state.restaurant.default_gst_percent || 5
          );
      subtotal += lineSub;
      tax += lineSub * (gstPct / 100);
      count += Number(l.qty || 0);
    }
    return {
      subtotal: Math.round(subtotal * 100) / 100,
      tax: Math.round(tax * 100) / 100,
      total: Math.round((subtotal + tax) * 100) / 100,
      count: count,
      gstEnabled: gstEnabled
    };
  }

  // --- API Calls ---
  function fetchTableMenu(attempt, manualRefresh) {
    var retryIdx = typeof attempt === 'number' ? attempt : 0;
    if (!ROUTE.slug || !ROUTE.tableCode) {
      state.loading = false;
      state.loadError = 'Invalid table QR URL. Please scan the QR code on your dining table.';
      render();
      return Promise.resolve(false);
    }
    if (menuRetryTimer) {
      clearTimeout(menuRetryTimer);
      menuRetryTimer = null;
    }
    if (!state.hasLoadedMenu) {
      state.loading = true;
      if (state.loadError && retryIdx === 0) {
        state.loadError = '';
        render();
      }
      if (retryIdx > 0) setColdStart(true);
    }
    var qp = [];
    if (TABLE_SIG) qp.push('sig=' + encodeURIComponent(TABLE_SIG));
    if (state.hasLoadedMenu) qp.push('refresh=1');
    var url = apiUrl(
      '/api/v1/public/r/' +
        encodeURIComponent(ROUTE.slug) +
        '/t/' +
        encodeURIComponent(ROUTE.tableCode) +
        (qp.length ? '?' + qp.join('&') : '')
    );

    var coldTimer = setTimeout(function () {
      if (state.loading) setColdStart(true);
    }, 3000);

    function scheduleInitialRetry() {
      clearTimeout(coldTimer);
      setColdStart(true);
      state.loading = true;
      var delay = INITIAL_RETRY_DELAYS[retryIdx];
      menuRetryTimer = setTimeout(function () {
        menuRetryTimer = null;
        fetchTableMenu(retryIdx + 1, false);
      }, delay);
      return false;
    }

    return fetch(url, {
      cache: 'no-store',
      credentials: fetchCredentials(),
      headers: publicHeaders()
    })
      .then(function (res) {
        var isTransient =
          !res.ok && (res.status === 502 || res.status === 503 || res.status === 504);
        if (isTransient && !state.hasLoadedMenu && retryIdx < INITIAL_RETRY_DELAYS.length) {
          return { retry: true };
        }
        clearTimeout(coldTimer);
        setColdStart(false);
        return res
          .json()
          .catch(function () {
            return {};
          })
          .then(function (body) {
            return { ok: res.ok, status: res.status, body: body };
          });
      })
      .then(function (result) {
        if (result && result.retry) return scheduleInitialRetry();
        state.loading = false;
        if (!result.ok) {
          state.loadError =
            (result.body && (result.body.detail || result.body.error)) ||
            'Unable to load table menu (' + result.status + ').';
          render();
          return false;
        }
        var data = result.body;
        var wasLoaded = state.hasLoadedMenu;
        var prevKotIds = {};
        state.kots.forEach(function (k) {
          if (k && k.id) prevKotIds[k.id] = true;
        });

        state.hasLoadedMenu = true;
        state.loadError = '';
        setOffline('');
        if (data.restaurant) state.restaurant = data.restaurant;
        if (data.table) state.table = data.table;
        state.tableState = data.table_state || 'free';
        state.availableTables = Array.isArray(data.available_tables) ? data.available_tables : [];
        state.menuHidden = Boolean(data.menu_hidden);
        state.joined = Boolean(data.joined);
        state.sessionId = data.session_id || null;
        if (Array.isArray(data.categories)) state.categories = data.categories;
        if (Array.isArray(data.items)) state.items = data.items;

        var incomingKots = Array.isArray(data.kots) ? data.kots : [];
        state.kots = incomingKots;
        state.pendingOrders =
          state.joined && Array.isArray(data.pending_orders) ? data.pending_orders : [];

        var wasQrView = state.view === 'qr';
        var hasNewKotAfterQr =
          wasQrView &&
          incomingKots.some(function (k) {
            return k && k.id && !state.qrBaselineKotIds[k.id];
          });
        var hasNewKot = incomingKots.some(function (k) {
          return k && k.id && !prevKotIds[k.id];
        });
        if (
          incomingKots.length > 0 &&
          (hasNewKotAfterQr || !wasLoaded || (hasNewKot && !state.cart.length))
        ) {
          transitionToLiveTracker();
          if (wasQrView) {
            toast('Order sent to kitchen! Live dish status is now active.', {
              type: 'success',
              duration: 3600
            });
          }
        } else if (!state.joined && !state.kots.length && state.view === 'active') {
          state.view = 'browse';
        }

        reconcileCartWithLiveMenu();
        startBackgroundPoll();

        document.title =
          (state.restaurant.name || 'Dawatos') +
          ' · Table ' +
          (state.table.code || ROUTE.tableCode);
        updateContactFooter();
        render();
        if (manualRefresh) {
          toast('Menu & table status refreshed', { type: 'success' });
        }
        return true;
      })
      .catch(function () {
        if (!state.hasLoadedMenu && retryIdx < INITIAL_RETRY_DELAYS.length) {
          return scheduleInitialRetry();
        }
        clearTimeout(coldTimer);
        setColdStart(false);
        state.loading = false;
        if (!state.hasLoadedMenu) {
          state.loadError =
            'Unable to connect to restaurant menu. Check your internet connection and retry.';
        } else {
          setOffline('Weak signal — retrying menu load…');
        }
        render();
        return false;
      });
  }

  function reconcileCartWithLiveMenu() {
    if (!state.items.length || !state.cart.length) return;
    var byId = {};
    state.items.forEach(function (i) {
      byId[i.id] = i;
    });
    var removed = 0;
    state.cart = state.cart.filter(function (line) {
      var live = byId[line.menuItemId];
      if (!live || live.is_available === false) {
        removed++;
        return false;
      }
      var base = Number(live.price || 0);
      if (line.variantName && Array.isArray(live.variants)) {
        var v = live.variants.find(function (x) {
          return x.name === line.variantName;
        });
        if (v) base = Number(v.price || base);
      }
      line.name = live.name;
      line.unitPrice = base;
      line.gstPercent = Number(
        live.gst_percent != null ? live.gst_percent : state.restaurant.default_gst_percent || 5
      );
      return true;
    });
    if (removed > 0) {
      saveCartToStorage();
      toast(removed + ' sold-out item(s) removed from cart', { type: 'warning' });
    }
  }

  function updateContactFooter() {
    var el = document.getElementById('restaurantContactFooter');
    if (!el) return;
    var parts = [];
    if (state.restaurant.phone) parts.push(state.restaurant.phone);
    if (state.restaurant.address) parts.push(state.restaurant.address);
    if (state.restaurant.gstin) parts.push('GSTIN: ' + state.restaurant.gstin);
    if (parts.length) {
      el.textContent = parts.join(' · ');
      el.classList.remove('hidden');
    } else {
      el.classList.add('hidden');
    }
  }

  // --- Self-Contained Order QR Generation (PGO v2) + Live Call Waiter ---
  function buildOrderQrPayload(orderRef, includeFallbackMeta) {
    var items = state.cart.map(function (line) {
      var addOnNames = (line.addOns || []).map(function (a) {
        return a.name;
      });
      var noteParts = [];
      if (Array.isArray(line.prepTags) && line.prepTags.length) {
        noteParts.push('[' + line.prepTags.join(', ') + ']');
      }
      if ((line.notes || '').trim()) {
        noteParts.push(line.notes.trim());
      }
      var combinedNote = noteParts.join(' ');
      var addOnSum = (line.addOns || []).reduce(function (s, a) {
        return s + Number(a.price || 0);
      }, 0);
      var effPrice = Math.round((Number(line.unitPrice || 0) + addOnSum) * 100) / 100;

      var row = [
        line.menuItemId,
        line.qty,
        line.variantName || '',
        addOnNames,
        combinedNote
      ];
      if (includeFallbackMeta) {
        row.push(line.name);
        row.push(effPrice);
      } else {
        while (row.length > 2) {
          var last = row[row.length - 1];
          var isEmpty = last === '' || (Array.isArray(last) && last.length === 0);
          if (isEmpty) row.pop();
          else break;
        }
      }
      return row;
    });

    var payload = {
      t: 'PGO',
      v: 2,
      id: orderRef,
      i: items
    };
    var tableCode = (state.table.code || ROUTE.tableCode || '').trim().toUpperCase();
    if (tableCode) payload.tb = tableCode;
    if ((state.customerNote || '').trim()) payload.n = state.customerNote.trim();
    return JSON.stringify(payload);
  }

  function startWaiterCooldown(seconds) {
    if (waiterCooldownTimer) {
      clearInterval(waiterCooldownTimer);
      waiterCooldownTimer = null;
    }
    state.waiterCallCooldownSec = Math.max(0, Math.ceil(Number(seconds) || 0));
    if (state.waiterCallCooldownSec <= 0) return;
    waiterCooldownTimer = setInterval(function () {
      state.waiterCallCooldownSec = Math.max(0, state.waiterCallCooldownSec - 1);
      var btn = document.getElementById('callWaiterAgainBtn');
      if (btn) {
        if (state.waiterCallCooldownSec > 0) {
          btn.disabled = true;
          btn.textContent = 'Waiter Notified (' + state.waiterCallCooldownSec + 's)';
        } else {
          btn.disabled = false;
          btn.innerHTML = ICONS.bell + 'Call Waiter Again';
        }
      }
      if (state.waiterCallCooldownSec <= 0) {
        clearInterval(waiterCooldownTimer);
        waiterCooldownTimer = null;
      }
    }, 1000);
  }

  function callWaiterApi(opts) {
    opts = opts || {};
    var url = apiUrl(
      '/api/v1/public/r/' +
        encodeURIComponent(ROUTE.slug) +
        '/t/' +
        encodeURIComponent(ROUTE.tableCode) +
        '/call-waiter'
    );
    var body = {
      sig: TABLE_SIG || null,
      order_ref: opts.orderRef || '',
      item_count: Number(opts.itemCount || 0),
      estimated_total: Number(opts.estimatedTotal || 0),
      reason: opts.reason || 'order_qr_ready',
      note: opts.note || ''
    };
    return fetch(url, {
      method: 'POST',
      credentials: fetchCredentials(),
      headers: publicHeaders({ 'Content-Type': 'application/json' }),
      body: JSON.stringify(body)
    })
      .then(function (res) {
        return res
          .json()
          .catch(function () {
            return {};
          })
          .then(function (data) {
            return { ok: res.ok, status: res.status, body: data };
          });
      })
      .catch(function () {
        return { ok: false, status: 0, body: {} };
      });
  }

  function generateOrderQrAndCallWaiter() {
    if (!state.cart.length) {
      toast('Add at least one dish first.', { type: 'warning' });
      return;
    }
    if (state.tableState === 'preBooked') {
      toast('This table is pre-booked. Please ask a waiter for an available table.', {
        type: 'warning',
        duration: 3600
      });
      render();
      return;
    }
    if (state.tableState === 'billing') {
      toast('Bill is being finalized — please ask your waiter to add more items.', {
        type: 'warning',
        duration: 3600
      });
      return;
    }

    saveCartToStorage();

    var ref = generateOrderRef();
    var payloadStr = buildOrderQrPayload(ref, true);
    if (payloadStr.length > 680) {
      payloadStr = buildOrderQrPayload(ref, false);
    }

    if (!window.PlateGridQR || typeof window.PlateGridQR.renderSvg !== 'function') {
      toast('QR generator failed to load. Please refresh the page.', { type: 'error' });
      return;
    }

    try {
      var baseline = {};
      state.kots.forEach(function (k) {
        if (k && k.id) baseline[k.id] = true;
      });
      state.qrBaselineKotIds = baseline;
      state.activeQrSvg = window.PlateGridQR.renderSvg(payloadStr, 4);
      state.activeOrderRef = ref;
      state.activeQrPayload = payloadStr;
      state.waiterCallState = 'calling';
      state.view = 'qr';
      render();
      window.scrollTo(0, 0);
    } catch (_) {
      toast('Order is too large for a single QR. Please split into two orders.', {
        type: 'error'
      });
      return;
    }

    var totals = computeCartTotals(state.cart);
    callWaiterApi({
      orderRef: ref,
      itemCount: totals.count,
      estimatedTotal: totals.total,
      reason: 'order_qr_ready',
      note: state.customerNote.trim()
    }).then(function (res) {
      if (state.view !== 'qr' || state.activeOrderRef !== ref) return;
      if (res.ok) {
        state.waiterCallState = 'sent';
        var waitSec = res.body && res.body.throttled ? res.body.retry_after_seconds || 15 : 15;
        startWaiterCooldown(waitSec);
        toast('Waiter notified! Show your Order QR when they arrive.', {
          type: 'success',
          duration: 3500
        });
      } else {
        state.waiterCallState = 'offline';
        toast('Order QR ready! Call your waiter to scan it.', {
          type: 'info',
          duration: 3200
        });
      }
      render();
    });
  }

  function pingWaiterAgain() {
    if (state.waiterCallCooldownSec > 0) return;
    var totals = computeCartTotals(state.cart);
    state.waiterCallState = 'calling';
    render();
    callWaiterApi({
      orderRef: state.activeOrderRef,
      itemCount: totals.count,
      estimatedTotal: totals.total,
      reason: 'order_qr_ready',
      note: state.customerNote.trim()
    }).then(function (res) {
      if (res.ok) {
        state.waiterCallState = 'sent';
        var waitSec = res.body && res.body.throttled ? res.body.retry_after_seconds || 15 : 15;
        startWaiterCooldown(waitSec);
        toast('Waiter alerted again for Table ' + (state.table.code || ROUTE.tableCode), {
          type: 'success'
        });
      } else {
        state.waiterCallState = 'offline';
        toast('Could not reach server — please wave to your waiter with this QR.', {
          type: 'warning'
        });
      }
      render();
    });
  }

  function callWaiterForPreBookedHelp() {
    if (state.preBookedHelpCalled) {
      toast('Waiter was already notified. They will assist you shortly.', { type: 'info' });
      return;
    }
    state.preBookedHelpCalled = true;
    render();
    callWaiterApi({
      orderRef: '',
      itemCount: 0,
      estimatedTotal: 0,
      reason: 'prebooked_help',
      note: 'Guest at pre-booked table needs available seating'
    }).then(function (res) {
      if (res.ok) {
        toast('Waiter notified! Someone will come to help seat you.', {
          type: 'success',
          duration: 3500
        });
      } else {
        state.preBookedHelpCalled = false;
        toast('Please ask a nearby waiter for an available table.', { type: 'warning' });
        render();
      }
    });
  }

  // --- Optional PIN Session + Direct Self-Order (Preserved for PIN-enabled Cloud Tables) ---
  function fetchSessionSnapshot() {
    if (!state.joined || !state.sessionId || state.view === 'closed') {
      return Promise.resolve(false);
    }
    return fetch(apiUrl('/api/v1/public/sessions/' + encodeURIComponent(state.sessionId)), {
      cache: 'no-store',
      credentials: fetchCredentials(),
      headers: publicHeaders()
    })
      .then(function (res) {
        if (res.status === 401 || res.status === 403 || res.status === 404) {
          return res
            .json()
            .catch(function () {
              return {};
            })
            .then(function () {
              handleRevokedOrClosed();
              return null;
            });
        }
        if (!res.ok) throw new Error('Session poll failed');
        return res.json();
      })
      .then(function (data) {
        if (!data) return false;
        setOffline('');
        if (data.status === 'closed') {
          handleSessionClosed(null, 'Your dining session has been closed.');
          return true;
        }
        state.tableState = data.status === 'billing' ? 'billing' : 'open';
        if (Array.isArray(data.kots)) state.kots = data.kots;
        if (Array.isArray(data.pending_orders)) state.pendingOrders = data.pending_orders;
        render();
        return true;
      })
      .catch(function () {
        setOffline('Signal interrupted — retrying live status…');
        return false;
      });
  }

  function handleRevokedOrClosed() {
    stopPolling();
    clearGuestToken();
    if (state.view === 'closed') return;
    var hadOrders = state.kots.slice();
    var hadPending = state.pendingOrders.slice();
    fetchTableMenu(0, false).then(function (ok) {
      if (!ok) return;
      if (state.tableState === 'free' && (hadOrders.length || hadPending.length)) {
        state.kots = hadOrders;
        handleSessionClosed(null, 'Thank you for dining with us!');
      } else if (!state.joined && state.tableState === 'open' && !state.kots.length) {
        toast('Table PIN was refreshed — enter the new 4-digit PIN or generate an Order QR.', {
          type: 'warning',
          duration: 4200
        });
      }
    });
  }

  function handleSessionClosed(receipt, reasonText) {
    stopPolling();
    closeWs(true);
    closeModal();
    clearUndoTimer();

    var lines = [];
    var subtotal = 0;
    var cgst = 0;
    var sgst = 0;
    var tax = 0;
    var discount = 0;
    var grandTotal = 0;
    var billNumber = '';
    var paymentMode = '';

    if (receipt && Array.isArray(receipt.items)) {
      lines = receipt.items;
      billNumber = receipt.bill_number || '';
      subtotal = Number(receipt.subtotal || 0);
      cgst = Number(receipt.cgst_amount || 0);
      sgst = Number(receipt.sgst_amount || 0);
      tax = Number(receipt.total_tax || 0);
      discount = Number(receipt.discount_amount || 0);
      grandTotal = Number(receipt.grand_total || 0);
      paymentMode = receipt.payment_mode || '';
    } else {
      for (var i = 0; i < state.kots.length; i++) {
        var kot = state.kots[i];
        if (kot.status === 'voided') continue;
        var items = kot.items || [];
        for (var j = 0; j < items.length; j++) {
          if (!items[j].isVoided) lines.push(items[j]);
        }
      }
      var calc = computeCartTotals(lines);
      subtotal = calc.subtotal;
      tax = calc.tax;
      grandTotal = calc.total;
    }

    state.closedSummary = {
      billNumber: billNumber,
      tableCode: state.table.code || ROUTE.tableCode,
      reason:
        reasonText ||
        (billNumber
          ? 'Bill settled — thank you for dining with us!'
          : 'Session closed — thank you for dining with us!'),
      lines: lines,
      subtotal: subtotal,
      cgst: cgst,
      sgst: sgst,
      tax: tax,
      discount: discount,
      grandTotal: grandTotal,
      paymentMode: paymentMode
    };
    state.joined = false;
    state.sessionId = null;
    state.tableState = 'free';
    clearGuestToken();
    clearCartStorage();
    state.view = 'closed';
    render();
  }

  function submitPinJoin(pinCode) {
    if (state.pinBusy || !/^\d{4}$/.test(pinCode)) return;
    state.pinBusy = true;
    state.pinError = '';
    renderModal();

    var url = apiUrl(
      '/api/v1/public/r/' +
        encodeURIComponent(ROUTE.slug) +
        '/t/' +
        encodeURIComponent(ROUTE.tableCode) +
        '/join'
    );
    fetch(url, {
      method: 'POST',
      credentials: fetchCredentials(),
      headers: publicHeaders({ 'Content-Type': 'application/json' }),
      body: JSON.stringify({ pin: pinCode, sig: TABLE_SIG || null })
    })
      .then(function (res) {
        return res
          .json()
          .catch(function () {
            return {};
          })
          .then(function (body) {
            return { ok: res.ok, status: res.status, body: body };
          });
      })
      .then(function (result) {
        state.pinBusy = false;
        if (!result.ok) {
          state.pinDigits = '';
          state.pinError =
            (result.body && (result.body.detail || result.body.error)) ||
            'Incorrect 4-digit table PIN.';
          if (result.status === 409) fetchTableMenu(0, false);
          renderModal();
          return;
        }
        var d = result.body;
        state.joined = true;
        state.sessionId = d.session_id || state.sessionId;
        if (d.guest_token) setGuestToken(d.guest_token);
        state.restaurant.require_waiter_qr_approval = Boolean(d.require_waiter_qr_approval);
        if (d.high_ticket_verify_threshold != null) {
          state.restaurant.high_ticket_verify_threshold = Number(d.high_ticket_verify_threshold);
        }
        state.pinDigits = '';
        state.pinError = '';
        reconnectWsWithCookie();
        fetchSessionSnapshot();
        toast('Table unlocked! Review your order before sending.', { type: 'success' });
        if (state.pinPendingAction === 'review' && state.cart.length > 0) {
          openReviewModal();
        } else {
          closeModal();
          if (state.kots.length || state.pendingOrders.length) state.view = 'active';
          render();
        }
      })
      .catch(function () {
        state.pinBusy = false;
        state.pinError = 'Network error verifying PIN. Please try again.';
        renderModal();
      });
  }

  function clearUndoTimer() {
    if (undoTimer) {
      clearInterval(undoTimer);
      undoTimer = null;
    }
  }

  function startUndoGraceWindow() {
    if (!state.cart.length || !state.joined || !state.sessionId) return;
    clearUndoTimer();
    var snapshotItems = state.cart.map(function (c) {
      return {
        menuItemId: c.menuItemId,
        variantName: c.variantName || null,
        addOns: (c.addOns || []).map(function (a) {
          return { name: a.name };
        }),
        qty: c.qty,
        notes: c.notes || '',
        prepTags: Array.isArray(c.prepTags) ? c.prepTags.slice() : []
      };
    });
    state.pendingDispatch = {
      idempotencyKey: generateUuidV4(),
      items: snapshotItems,
      note: state.customerNote.trim()
    };
    state.modalType = 'undo';
    state.undoStartedAt = Date.now();
    state.undoRemainingMs = UNDO_WINDOW_MS;
    renderModal();

    undoTimer = setInterval(function () {
      var elapsed = Date.now() - state.undoStartedAt;
      var rem = Math.max(0, UNDO_WINDOW_MS - elapsed);
      state.undoRemainingMs = rem;
      var prog = document.getElementById('undoProgressBar');
      var secEl = document.getElementById('undoSecondsLabel');
      var countText = document.getElementById('undoCountdownText');
      var secs = Math.max(0, Math.ceil(rem / 1000));
      if (prog) prog.value = rem;
      if (secEl) secEl.textContent = secs + 's';
      if (countText) {
        countText.textContent =
          rem > 0 ? 'Sending to kitchen in ' + secs + 's…' : 'Sending to kitchen now…';
      }
      if (rem <= 0) {
        clearUndoTimer();
        dispatchOrderToCloud();
      }
    }, 50);
  }

  function cancelUndoAndReturnToReview() {
    clearUndoTimer();
    state.pendingDispatch = null;
    state.undoRemainingMs = UNDO_WINDOW_MS;
    toast('Order paused — review or edit your items.', { type: 'info' });
    openReviewModal();
  }

  function dispatchOrderToCloud() {
    clearUndoTimer();
    if (state.submitting || !state.pendingDispatch || !state.sessionId) return;
    state.submitting = true;
    renderModal();

    var dispatch = state.pendingDispatch;
    fetch(apiUrl('/api/v1/public/sessions/' + encodeURIComponent(state.sessionId) + '/orders'), {
      method: 'POST',
      credentials: fetchCredentials(),
      headers: publicHeaders({ 'Content-Type': 'application/json' }),
      body: JSON.stringify({
        idempotency_key: dispatch.idempotencyKey,
        items: dispatch.items,
        note: dispatch.note
      })
    })
      .then(function (res) {
        return res
          .json()
          .catch(function () {
            return {};
          })
          .then(function (body) {
            return { ok: res.ok, status: res.status, body: body };
          });
      })
      .then(function (result) {
        state.submitting = false;
        if (result.status === 401) {
          state.joined = false;
          state.pendingDispatch = null;
          closeModal();
          toast('Session expired or bill settled.', { type: 'warning' });
          handleRevokedOrClosed();
          return;
        }
        if (result.status === 409) {
          state.pendingDispatch = null;
          closeModal();
          state.tableState = 'billing';
          toast(
            (result.body && (result.body.detail || result.body.error)) || 'Bill is being prepared.',
            { type: 'warning' }
          );
          render();
          return;
        }
        if (!result.ok) {
          toast(
            (result.body && (result.body.detail || result.body.error)) ||
              'Could not send order to kitchen.',
            { type: 'error' }
          );
          openReviewModal();
          return;
        }
        state.pendingDispatch = null;
        if (
          result.body &&
          result.body.status === 'pending_waiter_approval' &&
          result.body.pending_order
        ) {
          upsertPendingOrder(result.body.pending_order);
          toast('Order sent for waiter approval!', { type: 'info', duration: 3500 });
        } else if (result.body && result.body.kot) {
          upsertKot(result.body.kot);
          toast('Sent straight to kitchen!', { type: 'success', duration: 3200 });
        }
        clearCartStorage();
        closeModal();
        state.view = 'active';
        setOffline('');
        render();
        window.scrollTo(0, 0);
      })
      .catch(function () {
        state.submitting = false;
        setOffline('Weak signal — keeping same order key. Retry to avoid duplicates.');
        toast('Connection dropped while sending. Tap Send Now to safely retry.', {
          type: 'error',
          duration: 4200
        });
        renderModal();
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

  function upsertPendingOrder(ord) {
    if (!ord || !ord.id) return;
    var found = false;
    for (var i = 0; i < state.pendingOrders.length; i++) {
      if (state.pendingOrders[i].id === ord.id) {
        state.pendingOrders[i] = ord;
        found = true;
        break;
      }
    }
    if (!found) state.pendingOrders.unshift(ord);
  }

  // --- Polling & Public WebSocket ---
  function startBackgroundPoll() {
    stopPolling();
    pollTimer = setInterval(function () {
      if (state.view === 'closed') {
        stopPolling();
        return;
      }
      if (!state.wsConnected) {
        if (state.joined && state.sessionId) fetchSessionSnapshot();
        else fetchTableMenu(0, false);
      }
    }, 8000);
  }

  function stopPolling() {
    if (pollTimer) {
      clearInterval(pollTimer);
      pollTimer = null;
    }
  }

  function closeWs(manual) {
    wsManualClose = Boolean(manual);
    if (wsRetryTimer) {
      clearTimeout(wsRetryTimer);
      wsRetryTimer = null;
    }
    if (wsHeartbeatTimer) {
      clearInterval(wsHeartbeatTimer);
      wsHeartbeatTimer = null;
    }
    if (ws) {
      var prev = ws;
      ws = null;
      prev.onopen = null;
      prev.onmessage = null;
      prev.onclose = null;
      prev.onerror = null;
      try {
        prev.close();
      } catch (_) {}
    }
    state.wsConnected = false;
  }

  function reconnectWsWithCookie() {
    closeWs(false);
    wsAttempts = 0;
    connectWs();
  }

  function connectWs() {
    if (!ROUTE.slug || !ROUTE.tableCode || state.view === 'closed') return;
    if (ws && (ws.readyState === 0 || ws.readyState === 1)) return;
    wsManualClose = false;
    if (wsRetryTimer) {
      clearTimeout(wsRetryTimer);
      wsRetryTimer = null;
    }
    var apiBase = getApiBaseUrl();
    var wsOrigin = '';
    if (apiBase) {
      try {
        var parsedApi = new URL(apiBase, window.location.origin);
        wsOrigin = (parsedApi.protocol === 'https:' ? 'wss:' : 'ws:') + '//' + parsedApi.host;
      } catch (_) {}
    }
    if (!wsOrigin) {
      var proto = window.location.protocol === 'https:' ? 'wss:' : 'ws:';
      wsOrigin = proto + '//' + window.location.host;
    }
    var url =
      wsOrigin +
      '/ws/public?slug=' +
      encodeURIComponent(ROUTE.slug) +
      '&table_code=' +
      encodeURIComponent(ROUTE.tableCode) +
      (TABLE_SIG ? '&sig=' + encodeURIComponent(TABLE_SIG) : '');
    var sock;
    try {
      sock = new WebSocket(url);
      ws = sock;
    } catch (_) {
      scheduleWsReconnect();
      return;
    }

    sock.onopen = function () {
      if (ws !== sock) return;
      state.wsConnected = true;
      wsAttempts = 0;
      setOffline('');
      var gtok = getGuestToken();
      if (gtok && sock.readyState === 1) {
        try {
          sock.send(JSON.stringify({ type: 'AUTH', guest_token: gtok }));
        } catch (_) {}
      }
      if (wsHeartbeatTimer) clearInterval(wsHeartbeatTimer);
      wsHeartbeatTimer = setInterval(function () {
        if (ws === sock && sock.readyState === 1) {
          try {
            sock.send(JSON.stringify({ type: 'PING' }));
          } catch (_) {}
        }
      }, 25000);
    };

    sock.onmessage = function (evt) {
      if (ws !== sock) return;
      var msg;
      try {
        msg = JSON.parse(evt.data);
      } catch (_) {
        return;
      }
      if (!msg || !msg.type) return;
      var payload = msg.payload || {};

      if (msg.type === 'MENU_UPDATED') {
        fetchTableMenu(0, false);
        return;
      }
      if (msg.type === 'CONFIG_UPDATED') {
        Object.assign(state.restaurant, payload);
        updateContactFooter();
        if (state.tableState === 'free') fetchTableMenu(0, false);
        else render();
        return;
      }
      if (msg.type === 'TABLE_UPDATED') {
        if (payload.table_id && state.table.id && payload.table_id !== state.table.id) {
          return;
        }
        var nextState = payload.table_state || state.tableState;
        var prev = state.tableState;
        state.tableState = nextState;
        if (payload.pre_booked_time != null) {
          state.table.pre_booked_time = payload.pre_booked_time;
        } else if (nextState === 'free' || nextState === 'open') {
          state.table.pre_booked_time = '';
          state.table.pre_booked_note = '';
          state.preBookedHelpCalled = false;
        }
        if (payload.pre_booked_note != null) {
          state.table.pre_booked_note = payload.pre_booked_note;
        }
        if (nextState === 'preBooked') {
          closeModal();
          fetchTableMenu(0, false);
          return;
        }
        if (prev === 'preBooked' && (nextState === 'free' || nextState === 'open')) {
          toast('Table ' + (state.table.code || ROUTE.tableCode) + ' is now available!', {
            type: 'success',
            duration: 3600
          });
          fetchTableMenu(0, false);
        } else if (prev === 'free' && nextState === 'open') {
          toast(
            state.view === 'qr'
              ? 'Waiter confirmed Table ' + (state.table.code || ROUTE.tableCode) + '!'
              : 'Table ' + (state.table.code || ROUTE.tableCode) + ' is now active!',
            { type: 'success', duration: 3600 }
          );
          fetchTableMenu(0, false);
        } else if (
          nextState === 'free' &&
          (state.joined || state.kots.length > 0) &&
          state.view !== 'closed'
        ) {
          handleRevokedOrClosed();
        } else {
          render();
        }
        return;
      }
      if (msg.type === 'SESSION_CLOSED') {
        handleSessionClosed(payload.receipt || null, 'Bill settled — thank you for dining with us!');
        return;
      }
      if (msg.type === 'KOT_CREATED' || msg.type === 'KOT_UPDATED') {
        var isNewForQr =
          state.view === 'qr' &&
          (!payload || !payload.id || !state.qrBaselineKotIds[payload.id]);
        upsertKot(payload);
        if (isNewForQr) {
          transitionToLiveTracker();
          toast('Order sent to kitchen! Live dish status is now active.', {
            type: 'success',
            duration: 3500
          });
        }
        render();
        return;
      }
      if (msg.type === 'PENDING_QR_ORDER_CREATED' || msg.type === 'PENDING_QR_ORDER_UPDATED') {
        upsertPendingOrder(payload);
        render();
      }
    };

    sock.onclose = function (evt) {
      if (ws !== sock) return;
      state.wsConnected = false;
      if (wsHeartbeatTimer) {
        clearInterval(wsHeartbeatTimer);
        wsHeartbeatTimer = null;
      }
      ws = null;
      updateHeader();
      if (wsManualClose || state.view === 'closed') return;
      if (evt && evt.code === 4003) {
        handleRevokedOrClosed();
        return;
      }
      scheduleWsReconnect();
    };

    sock.onerror = function () {
      if (ws !== sock) return;
      try {
        sock.close();
      } catch (_) {}
    };
  }

  function scheduleWsReconnect() {
    if (wsRetryTimer || wsManualClose || state.view === 'closed') return;
    var delay = Math.min(1000 * Math.pow(2, Math.min(wsAttempts, 4)), 12000);
    wsAttempts++;
    wsRetryTimer = setTimeout(function () {
      wsRetryTimer = null;
      connectWs();
    }, delay);
  }

  // --- Cart Operations ---
  function addSimpleOrOpenModal(itemId) {
    var item = state.items.find(function (m) {
      return m.id === itemId;
    });
    if (!item || item.is_available === false) return;
    var variants = item.variants || [];
    var addOns = item.add_ons || [];
    if (variants.length || addOns.length) {
      openItemModal(item);
      return;
    }
    var key = itemCartKey(item.id, null, [], '', []);
    var existing = state.cart.find(function (c) {
      return c.key === key;
    });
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
        gstPercent: Number(
          item.gst_percent != null
            ? item.gst_percent
            : state.restaurant.default_gst_percent || 5
        ),
        notes: '',
        prepTags: [],
        dietaryType: item.dietary_type || 'veg'
      });
    }
    saveCartToStorage();
    toast('Added ' + item.name, { type: 'success' });
    render();
  }

  function changeSimpleQty(itemId, delta) {
    var idx = -1;
    for (var i = state.cart.length - 1; i >= 0; i--) {
      if (state.cart[i].menuItemId === itemId) {
        idx = i;
        break;
      }
    }
    if (idx < 0) {
      if (delta > 0) addSimpleOrOpenModal(itemId);
      return;
    }
    state.cart[idx].qty += delta;
    if (state.cart[idx].qty <= 0) state.cart.splice(idx, 1);
    saveCartToStorage();
    render();
  }

  function changeCartKeyQty(key, delta) {
    var idx = state.cart.findIndex(function (c) {
      return c.key === key;
    });
    if (idx < 0) return;
    state.cart[idx].qty += delta;
    if (state.cart[idx].qty <= 0) state.cart.splice(idx, 1);
    saveCartToStorage();
    if (!state.cart.length && (state.view === 'cart' || state.view === 'qr')) {
      state.view = 'browse';
      toast('Cart cleared');
    }
    if (state.modalType === 'review') {
      if (!state.cart.length) closeModal();
      else renderModal();
    }
    render();
  }

  function qtyInCartForItem(itemId) {
    return state.cart.reduce(function (sum, c) {
      return c.menuItemId === itemId ? sum + c.qty : sum;
    }, 0);
  }

  function openCartView() {
    if (!state.cart.length) {
      toast('Select at least one dish first.', { type: 'info' });
      return;
    }
    state.view = 'cart';
    render();
    window.scrollTo(0, 0);
  }

  // --- Modals ---
  function openItemModal(item) {
    var variants = item.variants || [];
    var defaultVariant = variants.length ? variants[0] : null;
    state.modalType = 'customize';
    state.modalItem = item;
    state.modalDraft = {
      variantName: defaultVariant ? defaultVariant.name : null,
      unitPrice: defaultVariant ? Number(defaultVariant.price) : Number(item.price || 0),
      addOns: [],
      qty: 1,
      notes: '',
      prepTags: []
    };
    renderModal();
  }

  function openPinModal(pendingAction) {
    state.modalType = 'pin';
    state.pinPendingAction = pendingAction || 'review';
    state.pinDigits = '';
    state.pinError = '';
    state.pinBusy = false;
    renderModal();
    var inp = document.getElementById('pinDirectInput');
    if (inp) inp.focus();
  }

  function openReviewModal() {
    if (!state.cart.length) {
      closeModal();
      return;
    }
    state.modalType = 'review';
    renderModal();
  }

  function closeModal() {
    clearUndoTimer();
    state.modalType = null;
    state.modalItem = null;
    state.modalDraft = null;
    state.pendingDispatch = null;
    var root = document.getElementById('modalRoot');
    if (root) root.innerHTML = '';
  }

  function confirmModalAdd() {
    var item = state.modalItem;
    var draft = state.modalDraft;
    if (!item || !draft) return;
    var key = itemCartKey(item.id, draft.variantName, draft.addOns, draft.notes, draft.prepTags);
    var existing = state.cart.find(function (c) {
      return c.key === key;
    });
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
        gstPercent: Number(
          item.gst_percent != null
            ? item.gst_percent
            : state.restaurant.default_gst_percent || 5
        ),
        notes: (draft.notes || '').trim(),
        prepTags: (draft.prepTags || []).slice(),
        dietaryType: item.dietary_type || 'veg'
      });
    }
    saveCartToStorage();
    closeModal();
    toast('Added ' + item.name + ' to cart', { type: 'success' });
    render();
  }

  // --- Header & Core Renderer ---
  function updateHeader() {
    document.getElementById('cafeName').textContent = state.restaurant.name || 'Dawatos Menu';
    var taglineEl = document.getElementById('cafeTagline');
    if (taglineEl) {
      var tagline = (state.restaurant.tagline || '').trim();
      if (tagline) {
        taglineEl.textContent = tagline;
        taglineEl.classList.remove('hidden');
      } else {
        taglineEl.textContent = '';
        taglineEl.classList.add('hidden');
      }
    }
    var brandMark = document.getElementById('brandMark');
    if (brandMark) {
      var logoUri = safeLogoDataUri(state.restaurant.logo_base64);
      if (logoUri !== lastRenderedLogo) {
        lastRenderedLogo = logoUri;
        if (logoUri) {
          brandMark.innerHTML = '';
          brandMark.classList.add('has-logo');
          var img = document.createElement('img');
          img.alt = state.restaurant.name || 'Restaurant logo';
          img.addEventListener('error', function () {
            lastRenderedLogo = '';
            brandMark.classList.remove('has-logo');
            brandMark.innerHTML = DEFAULT_BRAND_SVG;
          });
          img.src = logoUri;
          brandMark.appendChild(img);
        } else {
          brandMark.classList.remove('has-logo');
          brandMark.innerHTML = DEFAULT_BRAND_SVG;
        }
      }
    }

    var hasRoute = Boolean(ROUTE.slug && ROUTE.tableCode);
    var tCode = state.table.code || ROUTE.tableCode || '---';
    var pill = document.getElementById('tableStatusPill');
    var codeEl = document.getElementById('tableCode');
    var dot = document.getElementById('headerDot');
    var conn = document.getElementById('connLabel');

    document.getElementById('tableZone').textContent = state.table.zone || 'Live Digital Menu';

    pill.classList.remove('is-prebooked', 'is-active');
    if (!hasRoute) {
      codeEl.textContent = 'Scan QR';
      dot.className = 'status-dot green';
      conn.textContent = 'Ready';
    } else if (state.tableState === 'preBooked') {
      pill.classList.add('is-prebooked');
      codeEl.textContent = 'Table ' + tCode + ' · Booked';
      dot.className = 'status-dot purple';
      conn.textContent = 'Pre-Booked';
    } else if (state.view === 'closed') {
      codeEl.textContent = 'Table ' + tCode;
      dot.className = 'status-dot crimson';
      conn.textContent = 'Session Closed';
    } else if (state.offlineMsg) {
      codeEl.textContent = 'Table ' + tCode;
      dot.className = 'status-dot amber';
      conn.textContent = 'Reconnecting…';
    } else if (state.joined || state.kots.length > 0) {
      pill.classList.add('is-active');
      codeEl.textContent = 'Table ' + tCode;
      dot.className = 'status-dot green';
      conn.textContent = state.wsConnected ? 'Active · Live' : 'Active';
    } else if (state.tableState === 'open') {
      pill.classList.add('is-active');
      codeEl.textContent = 'Table ' + tCode;
      dot.className = 'status-dot green';
      conn.textContent = 'Table Open';
    } else {
      codeEl.textContent = 'Table ' + tCode;
      dot.className = 'status-dot green';
      conn.textContent = state.wsConnected ? 'Available · Live' : 'Available';
    }

    var strip = document.getElementById('modeStrip');
    if (
      (state.joined || state.kots.length > 0) &&
      state.view !== 'closed' &&
      state.tableState !== 'preBooked'
    ) {
      strip.classList.remove('hidden');
      document.getElementById('modeStripText').textContent =
        'Table ' + tCode + ' session active';
      document.getElementById('viewTrackerBtn').textContent =
        state.view === 'active' ? 'Menu' : 'Live KOTs';
    } else {
      strip.classList.add('hidden');
    }
  }

  function render() {
    updateHeader();
    var root = document.getElementById('appRoot');
    if (!ROUTE.slug || !ROUTE.tableCode) {
      root.innerHTML =
        '<section class="empty-state">' +
        '<div class="empty-icon">' + ICONS.qr + '</div>' +
        '<h2 class="empty-title">Scan Your Table QR Code</h2>' +
        '<p class="empty-sub">Point your phone camera at the QR code on your dining table to check availability, browse the live menu, and generate your Order QR for the waiter.</p>' +
        '<div class="workflow-strip" aria-label="How to order">' +
        '<div class="workflow-step"><span class="step-num">1</span><span>Scan dining table QR</span></div>' +
        '<span class="workflow-arrow" aria-hidden="true">→</span>' +
        '<div class="workflow-step"><span class="step-num">2</span><span>Select items &amp; generate Order QR</span></div>' +
        '<span class="workflow-arrow" aria-hidden="true">→</span>' +
        '<div class="workflow-step"><span class="step-num">3</span><span>Waiter scans QR &amp; places order</span></div>' +
        '</div>' +
        '</section>';
    } else if (state.loading) {
      root.innerHTML =
        '<section class="loading-state">' +
        '<div class="skeleton-card"></div>' +
        '<div class="skeleton-card"></div>' +
        '<div class="skeleton-card"></div>' +
        '<div class="skeleton-card"></div>' +
        '</section>';
    } else if (state.loadError) {
      root.innerHTML =
        '<section class="empty-state">' +
        '<div class="empty-icon">' + ICONS.warn + '</div>' +
        '<h2 class="empty-title">Menu Unavailable</h2>' +
        '<p class="empty-sub">' + esc(state.loadError) + '</p>' +
        '<button type="button" class="btn btn-primary" data-action="check-table">Retry</button>' +
        '</section>';
    } else if (state.tableState === 'preBooked') {
      root.innerHTML = renderPreBookedView();
    } else if (state.view === 'cart') {
      root.innerHTML = renderCartView();
    } else if (state.view === 'qr') {
      root.innerHTML = renderQrView();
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

  // --- View 1: Pre-Booked Gate (Strictly hides menu when table is pre-booked) ---
  function renderPreBookedView() {
    var code = state.table.code || ROUTE.tableCode;
    var zone = (state.table.zone || '').trim();
    var detailBits = [];
    if ((state.table.pre_booked_time || '').trim()) {
      detailBits.push('Reserved for ' + state.table.pre_booked_time.trim());
    }
    if ((state.table.pre_booked_note || '').trim()) {
      detailBits.push(state.table.pre_booked_note.trim());
    }

    var availHtml = '';
    if (state.availableTables && state.availableTables.length) {
      availHtml =
        '<div class="prebooked-available-wrap">' +
        '<div class="prebooked-available-label">Available Tables Right Now</div>' +
        '<div class="prebooked-available-list">' +
        state.availableTables
          .slice(0, 12)
          .map(function (t) {
            return (
              '<span class="avail-table-chip">' +
              '<span class="status-dot green"></span>' +
              esc(t.code) +
              (t.zone ? ' · ' + esc(t.zone) : '') +
              '</span>'
            );
          })
          .join('') +
        '</div></div>';
    }

    return (
      '<section class="prebooked-wrap">' +
      '<div class="prebooked-card" id="preBookedTableBanner" role="alert">' +
      '<div class="prebooked-icon-badge" aria-hidden="true">' + ICONS.calendarCheck + '</div>' +
      '<span class="prebooked-pill">ALREADY BOOKED</span>' +
      '<h2 class="prebooked-title">Table ' + esc(code) + ' is Pre-Booked</h2>' +
      '<p class="prebooked-desc">This table' +
      (zone ? ' (' + esc(zone) + ')' : '') +
      ' is currently reserved for a pre-booked guest. Please ask a waiter to seat you at an available table.</p>' +
      (detailBits.length
        ? '<div class="prebooked-details">' + esc(detailBits.join(' · ')) + '</div>'
        : '') +
      availHtml +
      '<div class="prebooked-actions">' +
      '<button type="button" class="btn btn-primary btn-block" data-action="check-table">' +
      ICONS.refresh +
      'Check Status Again</button>' +
      '<button type="button" id="callWaiterPrebookedBtn" class="btn btn-outline btn-block" data-action="prebook-call-waiter" ' +
      (state.preBookedHelpCalled ? 'disabled' : '') +
      '>' +
      ICONS.bell +
      (state.preBookedHelpCalled ? 'Waiter Notified' : 'Call Waiter for Seating') +
      '</button>' +
      '</div></div></section>'
    );
  }

  // --- View 2: Menu Browse View (Firebase Dawatos Apple HIG Design) ---
  function renderBrowseView() {
    var topBanner = '';
    if (state.tableState === 'billing') {
      topBanner =
        '<div class="banner amber"><div class="banner-lead">' +
        ICONS.receipt +
        '<div><p class="banner-title">Bill Prepared for Table ' +
        esc(state.table.code || ROUTE.tableCode) +
        '</p><p class="banner-sub">Please ask your waiter if you need to add more items.</p></div></div></div>';
    }

    var workflowStrip =
      '<section class="workflow-strip" aria-label="How to order">' +
      '<div class="workflow-step"><span class="step-num">1</span><span>Select dishes &amp; build cart</span></div>' +
      '<span class="workflow-arrow" aria-hidden="true">→</span>' +
      '<div class="workflow-step"><span class="step-num">2</span><span>Generate QR &amp; call waiter</span></div>' +
      '<span class="workflow-arrow" aria-hidden="true">→</span>' +
      '<div class="workflow-step"><span class="step-num">3</span><span>Waiter scans QR &amp; places order</span></div>' +
      '</section>';

    var searchHtml =
      '<div class="search-wrap">' +
      ICONS.search +
      '<input id="searchInput" class="search-input" type="search" placeholder="Search dishes, ingredients, or categories…" autocomplete="off" value="' +
      esc(state.search) +
      '">' +
      '<button type="button" id="searchClearBtn" class="search-clear' +
      (state.search ? '' : ' hidden') +
      '" data-action="clear-search" aria-label="Clear search">×</button></div>';

    var dietRow =
      '<div class="diet-row" role="tablist" aria-label="Dietary filter">' +
      dietChip('all', 'All', '') +
      dietChip('veg', 'Veg', 'veg') +
      dietChip('nonVeg', 'Non-Veg', 'nonveg') +
      dietChip('egg', 'Egg', 'egg') +
      '<button type="button" class="filter-chip ' +
      (state.dietFilter === 'bestseller' ? 'active' : '') +
      '" data-diet="bestseller">★ Bestsellers</button>' +
      '</div>';

    var activeCats = state.categories.filter(function (c) {
      return state.items.some(function (i) {
        return i.category_id === c.id;
      });
    });

    var catRow =
      '<div class="category-tabs" role="tablist" aria-label="Menu categories">' +
      '<button type="button" class="cat-tab ' +
      (state.categoryId === 'all' ? 'active' : '') +
      '" data-cat="all">All (' +
      state.items.length +
      ')</button>' +
      activeCats
        .map(function (c) {
          var cnt = state.items.filter(function (i) {
            return i.category_id === c.id;
          }).length;
          return (
            '<button type="button" class="cat-tab ' +
            (state.categoryId === c.id ? 'active' : '') +
            '" data-cat="' +
            esc(c.id) +
            '">' +
            esc(c.name) +
            ' (' +
            cnt +
            ')</button>'
          );
        })
        .join('') +
      '</div>';

    return (
      topBanner +
      workflowStrip +
      '<section class="filters-sticky">' +
      searchHtml +
      dietRow +
      catRow +
      '</section>' +
      '<div id="menuListContainer">' +
      renderMenuSectionsHtml() +
      '</div>'
    );
  }

  function dietChip(val, label, dotCls) {
    var active = state.dietFilter === val ? 'active' : '';
    var dot = dotCls ? '<span class="diet-dot ' + dotCls + '"></span>' : '';
    return (
      '<button type="button" class="filter-chip ' +
      active +
      '" data-diet="' +
      esc(val) +
      '">' +
      dot +
      esc(label) +
      '</button>'
    );
  }

  function renderMenuSectionsHtml() {
    var q = state.search.trim().toLowerCase();
    var catNameById = {};
    state.categories.forEach(function (c) {
      catNameById[c.id] = (c.name || '').toLowerCase();
    });

    var filtered = state.items.filter(function (item) {
      if (state.categoryId !== 'all' && item.category_id !== state.categoryId) return false;
      if (state.dietFilter === 'bestseller' && !item.is_best_seller) return false;
      if (
        (state.dietFilter === 'veg' ||
          state.dietFilter === 'nonVeg' ||
          state.dietFilter === 'egg') &&
        item.dietary_type !== state.dietFilter
      ) {
        return false;
      }
      if (q) {
        var hay = [
          item.name || '',
          item.description || '',
          item.sku || '',
          catNameById[item.category_id] || ''
        ]
          .join(' ')
          .toLowerCase();
        if (hay.indexOf(q) === -1) return false;
      }
      return true;
    });

    if (!filtered.length) {
      return (
        '<section class="empty-state">' +
        '<div class="empty-icon">' + ICONS.search + '</div>' +
        '<h2 class="empty-title">' +
        (state.items.length ? 'No matching dishes' : 'No menu items available') +
        '</h2>' +
        '<p class="empty-sub">' +
        (state.items.length
          ? 'Try clearing your search or switching category filters.'
          : 'This restaurant menu is currently empty.') +
        '</p>' +
        '<button type="button" class="btn btn-primary" data-action="reset-filters">' +
        (state.items.length ? 'Reset Filters' : 'Refresh') +
        '</button></section>'
      );
    }

    var catMap = {};
    state.categories.forEach(function (c, idx) {
      catMap[c.id] = {
        name: c.name,
        order: c.sort_order != null ? c.sort_order : idx,
        items: []
      };
    });
    var uncat = { name: 'Menu', order: 9999, items: [] };

    filtered.forEach(function (item) {
      if (catMap[item.category_id]) catMap[item.category_id].items.push(item);
      else uncat.items.push(item);
    });

    var groups = Object.keys(catMap)
      .map(function (k) {
        return catMap[k];
      })
      .concat([uncat])
      .filter(function (g) {
        return g.items.length > 0;
      })
      .sort(function (a, b) {
        return a.order - b.order;
      });

    return (
      '<section class="menu-sections">' +
      groups
        .map(function (g) {
          return (
            '<section class="category-block">' +
            '<div class="category-block-header">' +
            '<h2 class="category-title">' + esc(g.name) + '</h2>' +
            '<span class="category-count">' +
            g.items.length +
            ' dish' +
            (g.items.length === 1 ? '' : 'es') +
            '</span></div>' +
            '<div class="items-grid">' +
            g.items.map(renderDishCard).join('') +
            '</div></section>'
          );
        })
        .join('') +
      '</section>'
    );
  }

  function renderDishCard(item) {
    var available = item.is_available !== false;
    var variants = item.variants || [];
    var addOns = item.add_ons || [];
    var hasCustom = variants.length > 0 || addOns.length > 0;
    var qty = qtyInCartForItem(item.id);
    var diet = safeDiet(item.dietary_type);

    var displayPrice = money(item.price);
    if (variants.length) {
      var minV = variants.reduce(function (m, v) {
        return Math.min(m, Number(v.price || 0));
      }, Number(variants[0].price || item.price || 0));
      displayPrice = (variants.length > 1 ? 'From ' : '') + money(minV);
    }

    var actionHtml = '';
    if (!available) {
      actionHtml = '<button type="button" class="add-btn" disabled>Sold Out</button>';
    } else if (qty > 0 && !hasCustom) {
      actionHtml =
        '<div class="stepper">' +
        '<button type="button" data-qty-item="' + esc(item.id) + '" data-delta="-1" aria-label="Decrease">−</button>' +
        '<span>' + qty + '</span>' +
        '<button type="button" data-qty-item="' + esc(item.id) + '" data-delta="1" aria-label="Increase">+</button>' +
        '</div>';
    } else {
      var label = qty > 0 ? '+ Add (' + qty + ')' : hasCustom ? '+ Customize' : '+ Add';
      actionHtml =
        '<button type="button" class="add-btn" data-add-item="' + esc(item.id) + '">' +
        esc(label) +
        '</button>';
    }

    return (
      '<article class="dish-card ' + (available ? '' : 'unavailable') + '">' +
      '<div>' +
      '<div class="dish-badges">' +
      '<span class="diet-square ' + diet + '" title="' + esc(diet) + '"></span>' +
      (item.is_best_seller ? '<span class="badge-bestseller">★ Bestseller</span>' : '') +
      (!available ? '<span class="badge-soldout">Sold Out</span>' : '') +
      (item.prep_time_minutes ? '<span class="badge-prep">~' + esc(item.prep_time_minutes) + ' min</span>' : '') +
      '</div>' +
      '<h3 class="dish-name">' + esc(item.name) + '</h3>' +
      (item.description ? '<p class="dish-desc">' + esc(item.description) + '</p>' : '') +
      '</div>' +
      '<div class="dish-bottom">' +
      '<div class="dish-price-block">' +
      '<span class="dish-price">' + esc(displayPrice) + '</span>' +
      (hasCustom && available ? '<span class="dish-custom-hint">Customizable</span>' : '') +
      '</div>' +
      actionHtml +
      '</div></article>'
    );
  }

  // --- View 3: Full Cart View (Place Order -> Generate QR & Call Waiter) ---
  function renderCartView() {
    var totals = computeCartTotals(state.cart);
    var tCode = state.table.code || ROUTE.tableCode;
    var header =
      '<div class="view-header">' +
      '<button type="button" class="back-btn" data-action="go-browse">' + ICONS.back + 'Menu</button>' +
      '<h2 class="view-title">Your Cart</h2>' +
      '<button type="button" class="text-danger-btn" data-action="clear-cart">Clear</button>' +
      '</div>';

    if (!state.cart.length) {
      return (
        '<div class="stack-view">' +
        header +
        '<section class="empty-state">' +
        '<div class="empty-icon">' + ICONS.bag + '</div>' +
        '<h2 class="empty-title">Your cart is empty</h2>' +
        '<p class="empty-sub">Select dishes from the menu to build your order.</p>' +
        '<button type="button" class="btn btn-primary" data-action="go-browse">Browse Menu</button>' +
        '</section></div>'
      );
    }

    var callout =
      '<div class="waiter-callout-card" role="note">' +
      '<div class="waiter-callout-icon" aria-hidden="true">' + ICONS.bell + '</div>' +
      '<div class="waiter-callout-body">' +
      '<h3>Place Order by Generating QR &amp; Calling Waiter</h3>' +
      '<p>Tap <strong>Place Order · Generate QR &amp; Call Waiter</strong> below. Your waiter will be notified immediately, come to Table ' +
      esc(tCode) +
      ', scan your Order QR on their device, and place your order directly to the kitchen.</p>' +
      '</div></div>';

    var tableCard =
      '<div class="card-panel flex-between">' +
      '<div><div class="panel-label">Serving Table</div>' +
      '<div class="panel-value">Table ' +
      esc(tCode) +
      (state.table.zone ? ' · ' + esc(state.table.zone) : '') +
      '</div></div>' +
      '<span class="badge teal">Ready to Order</span></div>';

    var linesHtml = state.cart
      .map(function (c) {
        var metaParts = [];
        if (c.variantName) metaParts.push(c.variantName);
        if (c.addOns && c.addOns.length) {
          metaParts.push(
            '+ ' +
              c.addOns
                .map(function (a) {
                  return a.name;
                })
                .join(', ')
          );
        }
        var lineEff =
          Number(c.unitPrice || 0) +
          (c.addOns || []).reduce(function (s, a) {
            return s + Number(a.price || 0);
          }, 0);
        var tagMeta = prepTagMetaForMenuItem(c.menuItemId);
        var prepRow =
          '<div class="prep-chip-row">' +
          tagMeta.options
            .map(function (tag) {
              var active = Array.isArray(c.prepTags) && c.prepTags.indexOf(tag) !== -1;
              return (
                '<button type="button" class="prep-chip ' +
                (active ? 'active' : '') +
                '" data-cart-tag-key="' +
                esc(c.key) +
                '" data-tag="' +
                esc(tag) +
                '">' +
                esc(tag) +
                '</button>'
              );
            })
            .join('') +
          '</div>';

        return (
          '<div class="cart-item-row">' +
          '<div class="cart-item-info">' +
          '<div class="cart-item-title-line">' +
          '<span class="diet-square ' + safeDiet(c.dietaryType) + '"></span>' +
          '<span class="cart-item-name">' + esc(c.name) + '</span>' +
          '</div>' +
          (metaParts.length ? '<div class="cart-item-meta">' + esc(metaParts.join(' · ')) + '</div>' : '') +
          '<div class="cart-item-meta">' + esc(money(lineEff)) + ' each</div>' +
          prepRow +
          (c.notes ? '<div class="cart-item-note">Note: ' + esc(c.notes) + '</div>' : '') +
          '</div>' +
          '<div class="cart-item-controls">' +
          '<div class="stepper">' +
          '<button type="button" data-qty-key="' + esc(c.key) + '" data-delta="-1" aria-label="Decrease">' +
          (c.qty === 1 ? ICONS.trash : '−') +
          '</button>' +
          '<span>' + c.qty + '</span>' +
          '<button type="button" data-qty-key="' + esc(c.key) + '" data-delta="1" aria-label="Increase">+</button>' +
          '</div>' +
          '<span class="cart-item-line-total">' + esc(moneyExact(lineEff * c.qty)) + '</span>' +
          '</div></div>'
        );
      })
      .join('');

    var secondaryPinCta = '';
    if (state.tableState === 'open' && state.restaurant.enable_customer_self_order !== false) {
      if (state.joined) {
        secondaryPinCta =
          '<button type="button" class="btn btn-outline btn-block mt-2" id="cartContinueBtn">' +
          ICONS.check +
          'Send Directly to Kitchen (PIN Unlocked)</button>';
      } else {
        secondaryPinCta =
          '<button type="button" class="btn btn-outline btn-block mt-2" data-action="open-pin">' +
          ICONS.lock +
          'Have a 4-Digit Table PIN? Unlock Direct Order</button>';
      }
    }

    return (
      '<div class="stack-view">' +
      header +
      callout +
      tableCard +
      '<div class="card-panel">' +
      '<div class="panel-header-row">' +
      '<span class="panel-heading">Selected Items</span>' +
      '<span class="panel-muted">' +
      totals.count +
      ' item' +
      (totals.count === 1 ? '' : 's') +
      '</span></div>' +
      '<div class="cart-items-list">' + linesHtml + '</div></div>' +
      '<div class="card-panel">' +
      '<label for="tableNoteInput" class="panel-heading">Special Instructions for Kitchen (Optional)</label>' +
      '<textarea id="tableNoteInput" class="note-input" rows="2" maxlength="160" placeholder="e.g., Less spicy, serve starters first, Jain preparation…">' +
      esc(state.customerNote) +
      '</textarea></div>' +
      '<div class="card-panel">' +
      '<div class="summary-row"><span>Items Subtotal</span><strong>' + esc(moneyExact(totals.subtotal)) + '</strong></div>' +
      (totals.gstEnabled
        ? '<div class="summary-row"><span>Estimated GST</span><strong>' + esc(moneyExact(totals.tax)) + '</strong></div>'
        : '') +
      '<div class="summary-divider"></div>' +
      '<div class="summary-row summary-total"><span>Estimated Total</span><strong>' + esc(moneyExact(totals.total)) + '</strong></div>' +
      '<p class="summary-disclaimer">Final bill will be confirmed at your table by the waiter.</p>' +
      '<div class="mt-3">' +
      '<button type="button" class="btn btn-primary btn-lg btn-block" id="generateOrderQrBtn" data-action="generate-order-qr">' +
      ICONS.qr +
      'Place Order · Generate QR &amp; Call Waiter</button>' +
      secondaryPinCta +
      '</div></div></div>'
    );
  }

  // --- View 4: Order QR Ready View (Waiter Scans QR on Waiter Device) ---
  function renderQrView() {
    var totals = computeCartTotals(state.cart);
    var tCode = state.table.code || ROUTE.tableCode;
    var isCalling = state.waiterCallState === 'calling';
    var isSent = state.waiterCallState === 'sent';

    var calloutHtml =
      '<div class="waiter-callout-card ' + (isSent ? 'ready-callout' : '') + '">' +
      '<div class="waiter-callout-icon" aria-hidden="true">' +
      (isCalling ? '<span class="pg-spin"></span>' : isSent ? ICONS.checkCircle : ICONS.bell) +
      '</div>' +
      '<div class="waiter-callout-body">' +
      '<h3>' +
      (isCalling
        ? 'Calling Waiter to Table ' + esc(tCode) + '…'
        : isSent
        ? 'Waiter Called! Please Show This Order QR'
        : 'Please Call Your Waiter Now') +
      '</h3>' +
      '<p>' +
      (isSent
        ? 'Your waiter has been notified on their device for Table ' +
          esc(tCode) +
          '. Show this QR code when they arrive — they will scan it, confirm your items, and send your order to the kitchen.'
        : 'Show this QR code to your waiter. They will scan it on their device, read back every item with you, and place your order directly to the kitchen.') +
      '</p></div></div>';

    var summaryLines = state.cart
      .map(function (c) {
        var extras = [];
        if (c.variantName) extras.push(c.variantName);
        if (c.addOns && c.addOns.length) {
          extras.push(
            '+ ' +
              c.addOns
                .map(function (a) {
                  return a.name;
                })
                .join(', ')
          );
        }
        if (Array.isArray(c.prepTags) && c.prepTags.length) {
          extras.push(c.prepTags.join(', '));
        }
        if (c.notes) extras.push('Note: ' + c.notes);
        var eff =
          Number(c.unitPrice || 0) +
          (c.addOns || []).reduce(function (s, a) {
            return s + Number(a.price || 0);
          }, 0);
        return (
          '<div class="qr-summary-line">' +
          '<div><span class="qr-summary-qty">' +
          c.qty +
          '×</span><strong>' +
          esc(c.name) +
          '</strong>' +
          (extras.length ? '<div class="cart-item-meta">' + esc(extras.join(' · ')) + '</div>' : '') +
          '</div><strong>' +
          esc(moneyExact(eff * c.qty)) +
          '</strong></div>'
        );
      })
      .join('');

    return (
      '<div class="stack-view">' +
      '<div class="view-header">' +
      '<button type="button" class="back-btn" data-action="go-cart">' + ICONS.back + 'Edit Cart</button>' +
      '<h2 class="view-title">Order QR Ready</h2>' +
      '<span class="ref-badge" id="qrOrderRef">' + esc(state.activeOrderRef) + '</span>' +
      '</div>' +
      calloutHtml +
      '<div class="qr-card-shell">' +
      '<div class="qr-card-top">' +
      '<span class="qr-table-badge">Table ' + esc(tCode) + '</span>' +
      '<span class="qr-meta-pill">' +
      totals.count +
      ' item' +
      (totals.count === 1 ? '' : 's') +
      '</span></div>' +
      '<div id="qrSvgContainer" class="qr-svg-box" role="img" aria-label="Customer order QR code">' +
      state.activeQrSvg +
      '</div>' +
      '<p class="qr-scan-hint">Keep screen bright for quick waiter scanning</p>' +
      '</div>' +
      '<button type="button" class="btn btn-success btn-block" id="callWaiterAgainBtn" data-action="call-waiter-again" ' +
      (state.waiterCallCooldownSec > 0 || isCalling ? 'disabled' : '') +
      '>' +
      ICONS.bell +
      (state.waiterCallCooldownSec > 0
        ? 'Waiter Notified (' + state.waiterCallCooldownSec + 's)'
        : 'Call Waiter Again') +
      '</button>' +
      '<div class="card-panel">' +
      '<div class="panel-header-row">' +
      '<span class="panel-heading">Your Order Summary (Read-Along)</span>' +
      '<strong>' + esc(moneyExact(totals.total)) + '</strong>' +
      '</div>' +
      '<div class="qr-items-summary">' + summaryLines + '</div>' +
      (state.customerNote.trim()
        ? '<div class="qr-note-box">Kitchen Note: ' + esc(state.customerNote.trim()) + '</div>'
        : '') +
      '</div>' +
      '<div class="qr-actions-grid">' +
      '<button type="button" class="btn btn-outline btn-block" data-action="copy-order-code">Copy Order Code</button>' +
      '<button type="button" class="btn btn-secondary btn-block" data-action="new-order">Start New Order</button>' +
      '</div></div>'
    );
  }

  // --- View 5: Live KOT Tracker (Optional when PIN-joined) ---
  function renderActiveSessionView() {
    var allLines = [];
    for (var i = 0; i < state.kots.length; i++) {
      if (state.kots[i].status !== 'voided') {
        allLines = allLines.concat(state.kots[i].items || []);
      }
    }
    var totals = computeCartTotals(allLines);
    var banner =
      '<div class="banner ' +
      (state.tableState === 'billing' ? 'amber' : 'green') +
      '"><div class="banner-lead">' +
      ICONS.check +
      '<div><p class="banner-title">' +
      (state.tableState === 'billing'
        ? 'Bill Prepared — Awaiting Settlement'
        : 'Table ' + esc(state.table.code || ROUTE.tableCode) + ' Active') +
      '</p><p class="banner-sub">Live kitchen updates appear automatically below.</p></div></div>' +
      '<button type="button" class="icon-btn" data-action="check-status" aria-label="Refresh status" ' +
      (state.checkingStatus ? 'disabled' : '') +
      '>' +
      (state.checkingStatus ? '<span class="pg-spin"></span>' : ICONS.refresh) +
      '</button></div>';

    var orderMore =
      state.tableState === 'billing'
        ? '<div class="card-panel text-muted">Your bill is being prepared. Ask your waiter to add items.</div>'
        : '<button type="button" class="btn btn-primary btn-block" data-action="order-more">' +
          ICONS.plus +
          'Add More Dishes</button>';

    var pendingHtml = state.pendingOrders
      .filter(function (p) {
        return p.status === 'pending' || p.status === 'rejected';
      })
      .map(function (p) {
        var isRej = p.status === 'rejected';
        return (
          '<div class="banner ' +
          (isRej ? 'crimson' : 'amber') +
          '"><div class="banner-lead">' +
          ICONS.clock +
          '<div><p class="banner-title">' +
          (isRej ? 'Order Declined by Waiter' : 'Awaiting Waiter Approval') +
          '</p><p class="banner-sub">' +
          esc((p.items || []).length) +
          ' item(s) · Est. ' +
          esc(money(p.estimated_total)) +
          '</p></div></div></div>'
        );
      })
      .join('');

    var kotHtml = state.kots.length
      ? state.kots.map(renderKotCard).join('')
      : '<div class="empty-state"><h3 class="empty-title">No kitchen tickets yet</h3>' +
        '<p class="empty-sub">Your orders will appear here live once sent to the kitchen.</p></div>';

    var billCard = allLines.length
      ? '<div class="card-panel">' +
        '<div class="summary-row"><span>Running Subtotal</span><span class="mono">' +
        esc(moneyExact(totals.subtotal)) +
        '</span></div>' +
        (totals.gstEnabled
          ? '<div class="summary-row"><span>Estimated GST</span><span class="mono">' +
            esc(moneyExact(totals.tax)) +
            '</span></div>'
          : '') +
        '<div class="summary-divider"></div>' +
        '<div class="summary-row summary-total"><span>Current Estimate</span><span class="mono">' +
        esc(moneyExact(totals.total)) +
        '</span></div></div>'
      : '';

    return (
      '<div class="stack-view">' +
      banner +
      orderMore +
      pendingHtml +
      '<h3 class="menu-section-title">Live KOT Tracker</h3>' +
      kotHtml +
      billCard +
      '</div>'
    );
  }

  function renderKotCard(kot) {
    var st = kot.status || 'newOrder';
    var badgeCls =
      st === 'ready' || st === 'served'
        ? 'teal'
        : st === 'preparing'
        ? 'amber'
        : st === 'voided'
        ? 'crimson'
        : 'brand';
    var stLabel =
      st === 'newOrder'
        ? 'Sent'
        : st === 'preparing'
        ? 'Preparing'
        : st === 'ready'
        ? 'Ready'
        : st === 'served'
        ? 'Served'
        : 'Voided';
    var stepIdx =
      st === 'newOrder' ? 0 : st === 'preparing' ? 1 : st === 'ready' ? 2 : st === 'served' ? 3 : -1;
    var stepNames = ['Sent', 'Preparing', 'Ready', 'Served'];

    var prog =
      stepIdx >= 0
        ? '<div class="progress-wrap"><div class="progress-bar">' +
          [0, 1, 2, 3]
            .map(function (i) {
              var cls =
                i < stepIdx
                  ? 'done'
                  : i === stepIdx
                  ? st === 'served' || st === 'ready'
                    ? 'done'
                    : 'active'
                  : '';
              return '<div class="progress-seg ' + cls + '"></div>';
            })
            .join('') +
          '</div><div class="progress-labels">' +
          [0, 1, 2, 3]
            .map(function (i) {
              var lCls =
                i < stepIdx
                  ? 'done'
                  : i === stepIdx
                  ? st === 'served' || st === 'ready'
                    ? 'done'
                    : 'active'
                  : '';
              return '<span class="progress-step-label ' + lCls + '">' + stepNames[i] + '</span>';
            })
            .join('') +
          '</div></div>'
        : '';

    var lines = (kot.items || [])
      .map(function (it) {
        var ao = (it.addOns || [])
          .map(function (a) {
            return a.name;
          })
          .join(', ');
        return (
          '<div class="kot-line"><div class="kot-line-left">' +
          '<span class="diet-square ' + safeDiet(it.dietaryType) + '"></span>' +
          '<span class="kot-qty mono">' + esc(it.qty) + '×</span>' +
          '<div><div>' +
          esc(it.name) +
          (it.variantName ? ' (' + esc(it.variantName) + ')' : '') +
          (ao ? ' · +' + esc(ao) : '') +
          '</div>' +
          (Array.isArray(it.prepTags) && it.prepTags.length
            ? '<div class="cart-item-meta">' + esc(it.prepTags.join(', ')) + '</div>'
            : '') +
          (it.notes ? '<div class="cart-item-note">Note: ' + esc(it.notes) + '</div>' : '') +
          '</div></div>' +
          (it.isVoided
            ? '<span class="badge crimson">Voided</span>'
            : it.isServed
            ? '<span class="badge teal">Served</span>'
            : it.isDone
            ? '<span class="badge teal">Ready</span>'
            : '') +
          '</div>'
        );
      })
      .join('');

    return (
      '<div class="kot-card">' +
      '<div class="kot-head">' +
      '<strong class="mono kot-num">' + esc(kot.kot_number || 'KOT') + '</strong>' +
      '<span class="badge ' + badgeCls + '">' + esc(stLabel) + '</span>' +
      '</div><div>' +
      lines +
      (kot.notes ? '<div class="cart-item-note">Note: ' + esc(kot.notes) + '</div>' : '') +
      prog +
      '</div></div>'
    );
  }

  // --- View 6: Closed Session Receipt ---
  function renderClosedView() {
    var sum = state.closedSummary || {
      billNumber: '',
      tableCode: state.table.code || ROUTE.tableCode,
      reason: 'Thank you for dining with us!',
      lines: [],
      subtotal: 0,
      cgst: 0,
      sgst: 0,
      tax: 0,
      discount: 0,
      grandTotal: 0,
      paymentMode: ''
    };
    var linesHtml = (sum.lines || [])
      .map(function (it) {
        var addOnSum = (it.addOns || []).reduce(function (s, a) {
          return s + Number(a.price || 0);
        }, 0);
        return (
          '<div class="kot-line"><div class="kot-line-left">' +
          '<span class="kot-qty mono">' + esc(it.qty) + '×</span>' +
          '<span>' + esc(it.name) + (it.variantName ? ' (' + esc(it.variantName) + ')' : '') + '</span>' +
          '</div><span class="mono">' +
          esc(moneyExact((Number(it.unitPrice || 0) + addOnSum) * Number(it.qty || 1))) +
          '</span></div>'
        );
      })
      .join('');

    return (
      '<div class="stack-view">' +
      '<div class="receipt-hero">' +
      '<div class="receipt-icon-ring">' + ICONS.receipt + '</div>' +
      '<h2 class="receipt-title">Session Settled — Thank You!</h2>' +
      '<p class="receipt-sub">' + esc(sum.reason) + '</p>' +
      (sum.billNumber
        ? '<div class="badge brand mt-2"><span class="mono">Receipt ' +
          esc(sum.billNumber) +
          ' · Table ' +
          esc(sum.tableCode) +
          '</span></div>'
        : '') +
      '</div>' +
      (linesHtml
        ? '<div class="card-panel"><h3 class="panel-heading mb-2">Digital Receipt Summary</h3>' +
          linesHtml +
          '<div class="summary-divider"></div>' +
          '<div class="summary-row"><span>Subtotal</span><span class="mono">' + esc(moneyExact(sum.subtotal)) + '</span></div>' +
          (sum.discount > 0
            ? '<div class="summary-row"><span>Discount</span><span class="mono">-' + esc(moneyExact(sum.discount)) + '</span></div>'
            : '') +
          '<div class="summary-row"><span>GST</span><span class="mono">' +
          esc(moneyExact(sum.cgst > 0 || sum.sgst > 0 ? sum.cgst + sum.sgst : sum.tax)) +
          '</span></div>' +
          '<div class="summary-row summary-total"><span>Paid Total' +
          (sum.paymentMode ? ' (' + esc(sum.paymentMode.toUpperCase()) + ')' : '') +
          '</span><span class="mono">' + esc(moneyExact(sum.grandTotal)) + '</span></div></div>'
        : '') +
      '<button type="button" class="btn btn-primary btn-block" data-action="start-fresh">Browse Menu Again</button>' +
      '</div>'
    );
  }

  function renderStickyCartBar() {
    var wrap = document.getElementById('cartBarWrap');
    var totals = computeCartTotals(state.cart);
    if (
      state.view !== 'browse' ||
      state.tableState === 'preBooked' ||
      state.loading ||
      state.loadError ||
      totals.count === 0
    ) {
      wrap.classList.add('hidden');
      wrap.innerHTML = '';
      return;
    }
    wrap.classList.remove('hidden');
    wrap.innerHTML =
      '<button type="button" class="cart-bar-btn" id="stickyCartBtn">' +
      '<div class="cart-bar-left">' +
      '<span class="cart-count-pill">' +
      totals.count +
      ' item' +
      (totals.count === 1 ? '' : 's') +
      '</span>' +
      '<span class="cart-bar-total">' +
      esc(money(totals.total)) +
      '</span></div>' +
      '<div class="cart-bar-right"><span>View Cart</span>' +
      ICONS.chevron +
      '</div></button>';

    var btn = document.getElementById('stickyCartBtn');
    if (btn) btn.addEventListener('click', openCartView);
  }

  // --- Modal Renderers ---
  function renderModal() {
    var root = document.getElementById('modalRoot');
    if (!root) return;
    if (state.modalType === 'customize') renderCustomizeModal(root);
    else if (state.modalType === 'pin') renderPinModal(root);
    else if (state.modalType === 'review') renderReviewModal(root);
    else if (state.modalType === 'undo') renderUndoModal(root);
    else root.innerHTML = '';
  }

  function renderCustomizeModal(root) {
    var item = state.modalItem;
    var draft = state.modalDraft;
    if (!item || !draft) {
      root.innerHTML = '';
      return;
    }
    var unitPlusAddOns =
      Number(draft.unitPrice || 0) +
      draft.addOns.reduce(function (s, a) {
        return s + Number(a.price || 0);
      }, 0);
    var total = unitPlusAddOns * draft.qty;

    var variantsHtml =
      item.variants && item.variants.length
        ? '<div class="option-group"><div class="option-label">Choose Portion / Variant <span class="req-pill">Required</span></div>' +
          item.variants
            .map(function (v) {
              var sel = draft.variantName === v.name;
              return (
                '<label class="option-row ' + (sel ? 'selected' : '') + '">' +
                '<span class="flex-row-gap"><input type="radio" name="pg_variant" value="' +
                esc(v.name) +
                '" ' +
                (sel ? 'checked' : '') +
                '><span>' +
                esc(v.name) +
                '</span></span><strong class="mono">' +
                esc(money(v.price)) +
                '</strong></label>'
              );
            })
            .join('') +
          '</div>'
        : '';

    var addOnsHtml =
      item.add_ons && item.add_ons.length
        ? '<div class="option-group"><div class="option-label">Add-Ons &amp; Extras <span class="opt-pill">Optional</span></div>' +
          item.add_ons
            .map(function (a) {
              var sel = draft.addOns.some(function (x) {
                return x.name === a.name;
              });
              return (
                '<label class="option-row ' + (sel ? 'selected' : '') + '">' +
                '<span class="flex-row-gap"><input type="checkbox" data-addon="' +
                esc(a.name) +
                '" data-price="' +
                esc(a.price) +
                '" ' +
                (sel ? 'checked' : '') +
                '><span>' +
                esc(a.name) +
                '</span></span><span class="mono">+' +
                esc(money(a.price)) +
                '</span></label>'
              );
            })
            .join('') +
          '</div>'
        : '';

    var tagMeta = prepTagMetaForMenuItem(item.id);
    var prepTagsHtml =
      '<div class="option-group"><div class="option-label">' +
      esc(tagMeta.label) +
      ' <span class="opt-pill">Optional</span></div>' +
      '<div class="prep-chip-row">' +
      tagMeta.options
        .map(function (tag) {
          var active = (draft.prepTags || []).indexOf(tag) !== -1;
          return (
            '<button type="button" class="prep-chip ' +
            (active ? 'active' : '') +
            '" data-draft-tag="' +
            esc(tag) +
            '">' +
            esc(tag) +
            '</button>'
          );
        })
        .join('') +
      '</div></div>';

    root.innerHTML =
      '<div class="overlay" id="modalOverlay">' +
      '<div class="sheet" role="dialog" aria-modal="true">' +
      '<div class="sheet-head"><div>' +
      '<div class="flex-row-gap"><span class="diet-square ' +
      safeDiet(item.dietary_type) +
      '"></span><h3 class="sheet-title">' +
      esc(item.name) +
      '</h3></div>' +
      (item.description ? '<p class="sheet-subtitle">' + esc(item.description) + '</p>' : '') +
      '</div><button type="button" class="icon-btn" id="modalCloseBtn" aria-label="Close">×</button></div>' +
      '<div class="sheet-body">' +
      variantsHtml +
      addOnsHtml +
      prepTagsHtml +
      '<div class="option-group"><label for="modalNoteInput" class="option-label">Item Note <span class="opt-pill">Optional</span></label>' +
      '<input id="modalNoteInput" class="text-input" type="text" maxlength="80" placeholder="e.g., Less spicy, no onion, extra crispy…" value="' +
      esc(draft.notes) +
      '"></div></div>' +
      '<div class="sheet-foot"><div class="modal-footer-actions">' +
      '<div class="stepper lg-stepper">' +
      '<button type="button" id="modalMinus" aria-label="Decrease">−</button>' +
      '<span>' + draft.qty + '</span>' +
      '<button type="button" id="modalPlus" aria-label="Increase">+</button>' +
      '</div>' +
      '<button type="button" class="btn btn-primary btn-lg flex-1" id="modalConfirmBtn">Add to Cart · ' +
      esc(money(total)) +
      '</button></div></div></div></div>';

    document.getElementById('modalOverlay').addEventListener('click', function (e) {
      if (e.target.id === 'modalOverlay') closeModal();
    });
    document.getElementById('modalCloseBtn').addEventListener('click', closeModal);
    document.getElementById('modalMinus').addEventListener('click', function () {
      if (draft.qty > 1) {
        draft.qty--;
        renderModal();
      }
    });
    document.getElementById('modalPlus').addEventListener('click', function () {
      if (draft.qty < 30) {
        draft.qty++;
        renderModal();
      }
    });
    document.getElementById('modalNoteInput').addEventListener('input', function (e) {
      draft.notes = e.target.value;
    });
    document.getElementById('modalConfirmBtn').addEventListener('click', confirmModalAdd);

    root.querySelectorAll('input[name="pg_variant"]').forEach(function (r) {
      r.addEventListener('change', function () {
        var found = item.variants.find(function (v) {
          return v.name === r.value;
        });
        if (found) {
          draft.variantName = found.name;
          draft.unitPrice = Number(found.price || 0);
          renderModal();
        }
      });
    });
    root.querySelectorAll('input[data-addon]').forEach(function (cb) {
      cb.addEventListener('change', function () {
        var name = cb.getAttribute('data-addon');
        var price = Number(cb.getAttribute('data-price') || 0);
        if (cb.checked) {
          if (
            !draft.addOns.some(function (x) {
              return x.name === name;
            })
          ) {
            draft.addOns.push({ name: name, price: price });
          }
        } else {
          draft.addOns = draft.addOns.filter(function (x) {
            return x.name !== name;
          });
        }
        renderModal();
      });
    });
    root.querySelectorAll('[data-draft-tag]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var tag = btn.getAttribute('data-draft-tag');
        var tags = draft.prepTags || (draft.prepTags = []);
        var idx = tags.indexOf(tag);
        if (idx >= 0) tags.splice(idx, 1);
        else if (tags.length < 6) tags.push(tag);
        renderModal();
      });
    });
  }

  function renderPinModal(root) {
    var slotsHtml = [0, 1, 2, 3]
      .map(function (idx) {
        var ch = state.pinDigits[idx] || '';
        var cls = ch ? 'filled' : idx === state.pinDigits.length ? 'active' : '';
        return '<div class="pin-slot ' + cls + '">' + (ch ? '&bull;' : '') + '</div>';
      })
      .join('');

    var keys = ['1', '2', '3', '4', '5', '6', '7', '8', '9', 'clear', '0', 'back'];
    var keypadHtml = keys
      .map(function (k) {
        if (k === 'clear') {
          return '<button type="button" class="pin-key muted" data-pin-key="clear">Clear</button>';
        }
        if (k === 'back') {
          return '<button type="button" class="pin-key muted" data-pin-key="back" aria-label="Backspace">' + ICONS.back + '</button>';
        }
        return '<button type="button" class="pin-key mono" data-pin-key="' + k + '">' + k + '</button>';
      })
      .join('');

    root.innerHTML =
      '<div class="overlay" id="modalOverlay">' +
      '<div class="sheet" role="dialog" aria-modal="true" aria-labelledby="pinDialogTitle">' +
      '<div class="sheet-head"><div>' +
      '<h3 class="sheet-title" id="pinDialogTitle">Enter 4-Digit Table PIN</h3>' +
      '<p class="sheet-subtitle">Ask your waiter for Table ' +
      esc(state.table.code || ROUTE.tableCode) +
      "'s PIN to send orders directly.</p></div>" +
      '<button type="button" class="icon-btn" id="modalCloseBtn" aria-label="Close">×</button></div>' +
      '<div class="sheet-body">' +
      '<div class="pin-dots-wrap"><div class="pin-dots" aria-hidden="true">' +
      slotsHtml +
      '</div><input id="pinDirectInput" class="pin-direct-input" type="password" inputmode="numeric" pattern="[0-9]*" maxlength="4" autocomplete="one-time-code" aria-label="4-digit table PIN" value="' +
      esc(state.pinDigits) +
      '" ' +
      (state.pinBusy ? 'disabled' : '') +
      '></div>' +
      '<div class="pin-error-box" id="pinErrorMsg" role="alert">' + esc(state.pinError) + '</div>' +
      '<div class="pin-keypad">' + keypadHtml + '</div></div></div></div>';

    document.getElementById('modalOverlay').addEventListener('click', function (e) {
      if (e.target.id === 'modalOverlay') closeModal();
    });
    document.getElementById('modalCloseBtn').addEventListener('click', closeModal);
    var directInput = document.getElementById('pinDirectInput');
    if (directInput) {
      directInput.addEventListener('input', function (e) {
        var cleaned = String(e.target.value || '').replace(/\D/g, '').slice(0, 4);
        state.pinDigits = cleaned;
        if (e.target.value !== cleaned) e.target.value = cleaned;
        var slots = root.querySelectorAll('.pin-dots .pin-slot');
        for (var idx = 0; idx < slots.length; idx++) {
          var ch = state.pinDigits[idx] || '';
          slots[idx].className =
            'pin-slot ' + (ch ? 'filled' : idx === state.pinDigits.length ? 'active' : '');
          slots[idx].innerHTML = ch ? '&bull;' : '';
        }
        if (cleaned.length === 4) submitPinJoin(cleaned);
      });
    }
    root.querySelectorAll('[data-pin-key]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        if (state.pinBusy) return;
        var key = btn.getAttribute('data-pin-key');
        if (key === 'clear') {
          state.pinDigits = '';
          state.pinError = '';
        } else if (key === 'back') {
          state.pinDigits = state.pinDigits.slice(0, -1);
        } else if (state.pinDigits.length < 4) {
          state.pinDigits += key;
        }
        renderModal();
        if (state.pinDigits.length === 4) submitPinJoin(state.pinDigits);
      });
    });
  }

  function renderReviewModal(root) {
    var totals = computeCartTotals(state.cart);
    var linesHtml = state.cart
      .map(function (c) {
        var eff =
          Number(c.unitPrice || 0) +
          (c.addOns || []).reduce(function (s, a) {
            return s + Number(a.price || 0);
          }, 0);
        return (
          '<div class="cart-item-row"><div class="cart-item-info">' +
          '<div class="cart-item-title-line"><span class="diet-square ' +
          safeDiet(c.dietaryType) +
          '"></span><span class="cart-item-name">' +
          esc(c.name) +
          '</span></div>' +
          '<div class="cart-item-meta">' +
          esc(moneyExact(eff * c.qty)) +
          '</div></div><div class="stepper">' +
          '<button type="button" data-rev-key="' + esc(c.key) + '" data-delta="-1">−</button>' +
          '<span>' + c.qty + '</span>' +
          '<button type="button" data-rev-key="' + esc(c.key) + '" data-delta="1">+</button>' +
          '</div></div>'
        );
      })
      .join('');

    root.innerHTML =
      '<div class="overlay" id="modalOverlay">' +
      '<div class="sheet" role="dialog" aria-modal="true" aria-labelledby="reviewDialogTitle">' +
      '<div class="sheet-head"><div><h3 class="sheet-title" id="reviewDialogTitle">Check Your Order</h3>' +
      '<p class="sheet-subtitle">Table ' + esc(state.table.code || ROUTE.tableCode) + ' · ' + totals.count + ' item(s)</p></div>' +
      '<button type="button" class="icon-btn" id="modalCloseBtn" aria-label="Close">×</button></div>' +
      '<div class="sheet-body">' +
      '<div class="cart-items-list">' + linesHtml + '</div>' +
      '<div class="summary-row"><span>Subtotal</span><span class="mono">' + esc(moneyExact(totals.subtotal)) + '</span></div>' +
      (totals.gstEnabled
        ? '<div class="summary-row"><span>Estimated GST</span><span class="mono">' + esc(moneyExact(totals.tax)) + '</span></div>'
        : '') +
      '<div class="summary-row summary-total"><span>Order Total</span><span class="mono">' + esc(moneyExact(totals.total)) + '</span></div>' +
      '<div class="review-warning">' + ICONS.warn + '<span>Once sent to the kitchen, orders cannot be cancelled.</span></div>' +
      '</div><div class="sheet-foot"><div class="flex-row-gap">' +
      '<button type="button" class="btn btn-outline" id="reviewBackBtn">Add More</button>' +
      '<button type="button" class="btn btn-primary flex-1" id="reviewConfirmBtn">' +
      ICONS.check + 'Confirm &amp; Send · ' + esc(money(totals.total)) +
      '</button></div></div></div></div>';

    document.getElementById('modalOverlay').addEventListener('click', function (e) {
      if (e.target.id === 'modalOverlay') closeModal();
    });
    document.getElementById('modalCloseBtn').addEventListener('click', closeModal);
    document.getElementById('reviewBackBtn').addEventListener('click', closeModal);
    root.querySelectorAll('[data-rev-key]').forEach(function (el) {
      el.addEventListener('click', function () {
        changeCartKeyQty(el.getAttribute('data-rev-key'), Number(el.getAttribute('data-delta')));
      });
    });
    document.getElementById('reviewConfirmBtn').addEventListener('click', startUndoGraceWindow);
  }

  function renderUndoModal(root) {
    var rem = state.undoRemainingMs;
    var secs = Math.max(0, Math.ceil(rem / 1000));
    var busy = state.submitting;
    root.innerHTML =
      '<div class="overlay" id="modalOverlay">' +
      '<div class="sheet" role="dialog" aria-modal="true" aria-labelledby="undoDialogTitle">' +
      '<div class="undo-card">' +
      '<div class="undo-count-ring" id="undoSecondsLabel">' + secs + 's</div>' +
      '<h3 class="sheet-title" id="undoDialogTitle">' +
      (busy ? 'Dispatching to Kitchen…' : 'Sending to Kitchen…') +
      '</h3><p class="sheet-subtitle" id="undoCountdownText">' +
      (busy
        ? 'Confirming kitchen ticket with server…'
        : 'Sending to kitchen in ' + secs + 's… Tap Cancel & Edit if you forgot anything.') +
      '</p><progress id="undoProgressBar" class="undo-progress" max="' +
      UNDO_WINDOW_MS +
      '" value="' + rem + '"></progress>' +
      '<div class="undo-actions">' +
      '<button type="button" class="btn btn-outline flex-1" id="undoCancelBtn" ' + (busy ? 'disabled' : '') + '>Cancel &amp; Edit</button>' +
      '<button type="button" class="btn btn-primary flex-1" id="undoSendNowBtn" ' + (busy ? 'disabled' : '') + '>' +
      (busy ? '<span class="pg-spin"></span>Sending…' : ICONS.check + 'Send Now') +
      '</button></div></div></div></div>';

    var cancelBtn = document.getElementById('undoCancelBtn');
    if (cancelBtn) cancelBtn.addEventListener('click', cancelUndoAndReturnToReview);
    var sendNowBtn = document.getElementById('undoSendNowBtn');
    if (sendNowBtn) sendNowBtn.addEventListener('click', dispatchOrderToCloud);
  }

  // --- Event Binding ---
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
          listBox.innerHTML = renderMenuSectionsHtml();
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

    root.querySelectorAll('[data-cart-tag-key]').forEach(function (el) {
      el.addEventListener('click', function () {
        var cKey = el.getAttribute('data-cart-tag-key');
        var tag = el.getAttribute('data-tag');
        var itemObj = state.cart.find(function (c) {
          return c.key === cKey;
        });
        if (!itemObj) return;
        var tags = Array.isArray(itemObj.prepTags) ? itemObj.prepTags.slice() : [];
        var idx = tags.indexOf(tag);
        if (idx >= 0) tags.splice(idx, 1);
        else if (tags.length < 6) tags.push(tag);
        itemObj.prepTags = tags;
        itemObj.key = itemCartKey(
          itemObj.menuItemId,
          itemObj.variantName,
          itemObj.addOns,
          itemObj.notes,
          itemObj.prepTags
        );
        saveCartToStorage();
        render();
      });
    });

    var noteEl = document.getElementById('tableNoteInput');
    if (noteEl) {
      noteEl.addEventListener('input', function (e) {
        state.customerNote = e.target.value;
        saveCartToStorage();
      });
    }

    var cartContinueBtn = document.getElementById('cartContinueBtn');
    if (cartContinueBtn) {
      cartContinueBtn.addEventListener('click', function () {
        if (state.joined) openReviewModal();
        else openPinModal('review');
      });
    }

    root.querySelectorAll('[data-action]').forEach(function (el) {
      el.addEventListener('click', function () {
        var act = el.getAttribute('data-action');
        if (act === 'clear-search') {
          state.search = '';
          render();
        } else if (act === 'reset-filters') {
          if (state.items.length) {
            state.search = '';
            state.dietFilter = 'all';
            state.categoryId = 'all';
            render();
          } else {
            fetchTableMenu(0, true);
          }
        } else if (act === 'go-browse' || act === 'order-more') {
          state.view = 'browse';
          render();
          window.scrollTo(0, 0);
        } else if (act === 'go-cart') {
          state.view = 'cart';
          render();
          window.scrollTo(0, 0);
        } else if (act === 'clear-cart') {
          clearCartStorage();
          state.view = 'browse';
          toast('Cart cleared');
          render();
        } else if (act === 'generate-order-qr') {
          generateOrderQrAndCallWaiter();
        } else if (act === 'call-waiter-again') {
          pingWaiterAgain();
        } else if (act === 'prebook-call-waiter') {
          callWaiterForPreBookedHelp();
        } else if (act === 'copy-order-code') {
          if (!state.activeQrPayload) return;
          if (navigator.clipboard && navigator.clipboard.writeText) {
            navigator.clipboard.writeText(state.activeQrPayload).then(
              function () {
                toast('Order code copied — waiter can paste it in POS', { type: 'success' });
              },
              function () {
                toast('Unable to copy automatically', { type: 'warning' });
              }
            );
          } else {
            toast('Clipboard not supported on this browser', { type: 'warning' });
          }
        } else if (act === 'new-order') {
          clearCartStorage();
          state.activeOrderRef = '';
          state.activeQrPayload = '';
          state.activeQrSvg = '';
          state.waiterCallState = 'idle';
          state.view = 'browse';
          toast('Ready for a new order', { type: 'success' });
          render();
          window.scrollTo(0, 0);
        } else if (act === 'open-pin') {
          openPinModal(state.cart.length ? 'review' : 'tracker');
        } else if (act === 'check-table') {
          fetchTableMenu(0, true);
        } else if (act === 'check-status') {
          if (state.checkingStatus) return;
          state.checkingStatus = true;
          render();
          var done = function () {
            state.checkingStatus = false;
            render();
          };
          var refreshPromise =
            state.joined && state.sessionId
              ? fetchSessionSnapshot()
              : fetchTableMenu(0, true);
          refreshPromise.then(done, done);
        } else if (act === 'start-fresh') {
          state.closedSummary = null;
          state.kots = [];
          state.pendingOrders = [];
          state.joined = false;
          state.sessionId = null;
          clearCartStorage();
          state.view = 'browse';
          fetchTableMenu(0, false);
          connectWs();
        }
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
    container.querySelectorAll('[data-action="reset-filters"]').forEach(function (el) {
      el.addEventListener('click', function () {
        state.search = '';
        state.dietFilter = 'all';
        state.categoryId = 'all';
        render();
      });
    });
  }

  // Global Header & Visibility Listeners
  document.getElementById('refreshMenuBtn').addEventListener('click', function () {
    fetchTableMenu(0, true);
  });

  document.getElementById('netRetryBtn').addEventListener('click', function () {
    if (state.retryingNet) return;
    state.retryingNet = true;
    var retryBtn = document.getElementById('netRetryBtn');
    retryBtn.disabled = true;
    retryBtn.innerHTML = '<span class="pg-spin"></span>Retrying…';
    var p1 = fetchTableMenu(0, false);
    var p2 = state.joined && state.sessionId ? fetchSessionSnapshot() : Promise.resolve(false);
    connectWs();
    var finish = function () {
      state.retryingNet = false;
      retryBtn.disabled = false;
      retryBtn.textContent = 'Retry';
    };
    Promise.all([p1, p2]).then(finish, finish);
  });

  document.getElementById('viewTrackerBtn').addEventListener('click', function () {
    state.view = state.view === 'active' ? 'browse' : 'active';
    render();
    window.scrollTo(0, 0);
  });

  document.getElementById('tableStatusPill').addEventListener('click', function () {
    if (state.joined || state.kots.length > 0) {
      state.view = state.view === 'active' ? 'browse' : 'active';
      render();
    } else {
      fetchTableMenu(0, true);
    }
  });

  document.addEventListener('visibilitychange', function () {
    if (document.visibilityState === 'visible' && state.hasLoadedMenu && state.view !== 'closed') {
      fetchTableMenu(0, false);
    }
  });

  // --- Theme Switching ---
  function getCurrentTheme() {
    return document.documentElement.getAttribute('data-theme') === 'dark' ? 'dark' : 'light';
  }

  function applyTheme(theme, persist) {
    var resolved = theme === 'dark' ? 'dark' : 'light';
    document.documentElement.setAttribute('data-theme', resolved);
    var meta = document.getElementById('pgThemeColorMeta');
    if (meta) meta.setAttribute('content', resolved === 'dark' ? '#000000' : '#F2F2F7');
    var btn = document.getElementById('themeToggleBtn');
    if (btn) {
      var label = resolved === 'dark' ? 'Switch to Light Mode' : 'Switch to Dark Mode';
      btn.setAttribute('aria-label', label);
      btn.setAttribute('title', label);
      btn.innerHTML = resolved === 'dark' ? ICONS.sun : ICONS.moon;
    }
    if (persist) {
      try {
        window.localStorage.setItem(THEME_STORAGE_KEY, resolved);
      } catch (_) {}
    }
  }

  function spawnThemeWaveHalo(x, y, endRadius, targetIsDark, durationMs) {
    var halo = document.createElement('div');
    halo.className = 'pg-theme-wave-halo';
    halo.style.left = x + 'px';
    halo.style.top = y + 'px';
    halo.style.setProperty('--wave-agave', targetIsDark ? '#00D6B4' : '#008771');
    halo.style.setProperty('--wave-brass', targetIsDark ? '#DCA52E' : '#B68524');
    halo.style.setProperty(
      '--wave-agave-soft',
      targetIsDark ? 'rgba(0, 214, 180, 0.30)' : 'rgba(0, 135, 113, 0.24)'
    );
    halo.style.setProperty(
      '--wave-brass-soft',
      targetIsDark ? 'rgba(220, 165, 46, 0.42)' : 'rgba(182, 133, 36, 0.34)'
    );
    halo.style.setProperty(
      '--wave-brass-inner',
      targetIsDark ? 'rgba(220, 165, 46, 0.24)' : 'rgba(182, 133, 36, 0.18)'
    );
    document.body.appendChild(halo);

    var diameter = Math.ceil(endRadius * 2);
    var anim =
      typeof halo.animate === 'function'
        ? halo.animate(
            [
              { width: '0px', height: '0px', opacity: 0.0 },
              { width: Math.round(diameter * 0.28) + 'px', height: Math.round(diameter * 0.28) + 'px', opacity: 0.92, offset: 0.25 },
              { width: Math.round(diameter * 0.72) + 'px', height: Math.round(diameter * 0.72) + 'px', opacity: 0.68, offset: 0.68 },
              { width: diameter + 'px', height: diameter + 'px', opacity: 0.0 }
            ],
            {
              duration: durationMs,
              easing: 'cubic-bezier(0.22, 0.61, 0.36, 1)',
              fill: 'forwards'
            }
          )
        : null;

    var cleaned = false;
    function cleanup() {
      if (cleaned) return;
      cleaned = true;
      if (halo.parentNode) halo.parentNode.removeChild(halo);
    }
    if (anim && anim.finished) {
      anim.finished.then(cleanup, cleanup);
    } else {
      setTimeout(cleanup, durationMs + 40);
    }
    return cleanup;
  }

  function toggleTheme(event) {
    if (state.themeTransitioning) return;
    var nextTheme = getCurrentTheme() === 'dark' ? 'light' : 'dark';
    var reduced =
      window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (reduced || typeof document.startViewTransition !== 'function') {
      applyTheme(nextTheme, true);
      return;
    }

    var btn = document.getElementById('themeToggleBtn');
    var x = window.innerWidth - 36;
    var y = 30;
    if (btn && typeof btn.getBoundingClientRect === 'function') {
      var rect = btn.getBoundingClientRect();
      if (rect.width > 0 && rect.height > 0) {
        x = rect.left + rect.width / 2;
        y = rect.top + rect.height / 2;
      }
    } else if (event && typeof event.clientX === 'number' && typeof event.clientY === 'number') {
      x = event.clientX;
      y = event.clientY;
    }

    var endRadius = Math.hypot(
      Math.max(x, window.innerWidth - x),
      Math.max(y, window.innerHeight - y)
    );
    var durationMs = 640;

    state.themeTransitioning = true;
    var cleanupHalo = null;
    try {
      var tr = document.startViewTransition(function () {
        applyTheme(nextTheme, true);
      });
      if (tr && tr.ready) {
        tr.ready.then(
          function () {
            cleanupHalo = spawnThemeWaveHalo(x, y, endRadius, nextTheme === 'dark', durationMs);
            if (typeof document.documentElement.animate === 'function') {
              document.documentElement.animate(
                {
                  clipPath: [
                    'circle(0px at ' + x + 'px ' + y + 'px)',
                    'circle(' + Math.ceil(endRadius * 1.02) + 'px at ' + x + 'px ' + y + 'px)'
                  ]
                },
                {
                  duration: durationMs,
                  easing: 'cubic-bezier(0.22, 0.61, 0.36, 1)',
                  pseudoElement: '::view-transition-new(root)'
                }
              );
            }
          },
          function () {}
        );
      }
      if (tr && tr.finished) {
        tr.finished.then(
          function () {
            state.themeTransitioning = false;
            if (cleanupHalo) cleanupHalo();
          },
          function () {
            state.themeTransitioning = false;
            if (cleanupHalo) cleanupHalo();
          }
        );
      } else {
        state.themeTransitioning = false;
      }
    } catch (_) {
      state.themeTransitioning = false;
      if (cleanupHalo) cleanupHalo();
      applyTheme(nextTheme, true);
    }
  }

  var themeBtn = document.getElementById('themeToggleBtn');
  if (themeBtn) themeBtn.addEventListener('click', toggleTheme);
  applyTheme(getCurrentTheme(), false);

  // --- Boot Sequence ---
  function loadGuestConfigAndBoot() {
    fetch('/config.json', { cache: 'no-store' })
      .then(function (r) {
        return r.ok ? r.json() : {};
      })
      .catch(function () {
        return {};
      })
      .then(function (cfg) {
        if (cfg && typeof cfg === 'object') {
          if (typeof cfg.apiBaseUrl === 'string') APP_CONFIG.apiBaseUrl = cfg.apiBaseUrl;
          if (typeof cfg.restaurantSlug === 'string') {
            APP_CONFIG.restaurantSlug = cfg.restaurantSlug;
          }
          if (typeof cfg.brandName === 'string' && cfg.brandName.trim()) {
            APP_CONFIG.brandName = cfg.brandName.trim();
            state.restaurant.name = APP_CONFIG.brandName;
          }
          if (typeof cfg.footerNote === 'string' && cfg.footerNote.trim()) {
            var fn = document.getElementById('footerNote');
            if (fn) fn.textContent = cfg.footerNote.trim();
          }
        }
        var nextRoute = parseTableRoute(APP_CONFIG.restaurantSlug);
        if (nextRoute.slug && nextRoute.tableCode) {
          ROUTE = nextRoute;
          TABLE_SIG = captureAndStripQuerySig(ROUTE) || TABLE_SIG;
          CART_STORAGE_KEY =
            'pg_guest_cart::' +
            (ROUTE.slug || 'default') +
            '::' +
            (ROUTE.tableCode || 'tbl').toLowerCase();
          state.table.code = ROUTE.tableCode;
        }
        loadCartFromStorage();
        render();
        fetchTableMenu(0, false);
        connectWs();
      });
  }

  loadGuestConfigAndBoot();
})();
