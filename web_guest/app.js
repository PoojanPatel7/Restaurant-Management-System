(function () {
  'use strict';

  var UNDO_WINDOW_MS = 7000;
  var THEME_STORAGE_KEY = 'pg_customer_theme';
  var PREP_TAG_OPTIONS = ['Jain', 'Swaminarayan', 'No Onion/Garlic', 'Less Spicy', 'Extra Spicy'];
  var BEVERAGE_TAG_OPTIONS = ['Less Sugar', 'No Sugar', 'Less Ice', 'No Ice'];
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
  var APP_CONFIG = {
    apiBaseUrl: '',
    restaurantSlug: '',
    brandName: '',
    footerNote: 'Powered by Dawatos Cloud'
  };

  var ICONS = {
    search:
      '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="11" cy="11" r="8"/><path d="m21 21-4.3-4.3"/></svg>',
    x:
      '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M18 6 6 18"/><path d="m6 6 12 12"/></svg>',
    plus:
      '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M12 5v14M5 12h14"/></svg>',
    minus:
      '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round"><path d="M5 12h14"/></svg>',
    trash:
      '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 6h18"/><path d="M19 6v14c0 1-1 2-2 2H7c-1 0-2-1-2-2V6"/><path d="M8 6V4c0-1 1-2 2-2h4c1 0 2 1 2 2v2"/></svg>',
    clock:
      '<svg width="13" height="13" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="10"/><path d="M12 6v6l4 2"/></svg>',
    bag:
      '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M6 2 3 6v14a2 2 0 0 0 2 2h14a2 2 0 0 0 2-2V6l-3-4Z"/><path d="M3 6h18"/><path d="M16 10a4 4 0 0 1-8 0"/></svg>',
    check:
      '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="m20 6-11 11-5-5"/></svg>',
    lock:
      '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><rect width="18" height="11" x="3" y="11" rx="2" ry="2"/><path d="M7 11V7a5 5 0 0 1 10 0v4"/></svg>',
    warn:
      '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m10.29 3.86-8 14A2 2 0 0 0 4 21h16a2 2 0 0 0 1.71-3L13.71 3.86a2 2 0 0 0-3.42 0Z"/><path d="M12 9v4"/><path d="M12 17h.01"/></svg>',
    back:
      '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m15 18-6-6 6-6"/></svg>',
    refresh:
      '<svg width="17" height="17" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 12a9 9 0 0 1 15-6.7L21 8"/><path d="M21 3v5h-5"/><path d="M21 12a9 9 0 0 1-15 6.7L3 16"/><path d="M8 16H3v5"/></svg>',
    receipt:
      '<svg width="26" height="26" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M4 2v20l2-1 2 1 2-1 2 1 2-1 2 1 2-1 2 1V2l-2 1-2-1-2 1-2-1-2 1-2-1-2 1Z"/><path d="M8 7h8"/><path d="M8 11h8"/><path d="M8 15h5"/></svg>',
    chevron:
      '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"><path d="m9 18 6-6-6-6"/></svg>',
    sun:
      '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2"/><path d="M12 20v2"/><path d="m4.93 4.93 1.41 1.41"/><path d="m17.66 17.66 1.41 1.41"/><path d="M2 12h2"/><path d="M20 12h2"/><path d="m6.34 17.66-1.41 1.41"/><path d="m19.07 4.93-1.41 1.41"/></svg>',
    moon:
      '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"/></svg>'
  };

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

  var DEFAULT_BRAND_SVG =
    '<svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M3 2v7c0 1.1.9 2 2 2h4a2 2 0 0 0 2-2V2"/><path d="M7 2v20"/><path d="M21 15V2a5 5 0 0 0-5 5v6c0 1.1.9 2 2 2h3Zm0 0v7"/></svg>';
  var lastRenderedLogo = '';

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
      currency_symbol: '₹',
      gst_enabled_default: true,
      default_gst_percent: 5,
      enable_customer_self_order: true,
      require_waiter_qr_approval: false,
      high_ticket_verify_threshold: 3000
    },
    table: { id: '', code: ROUTE.tableCode || '---', name: '', zone: 'Main Hall' },
    tableState: 'free', // 'free' | 'open' | 'billing'
    menuHidden: false,
    joined: false,
    sessionId: null,
    categories: [],
    items: [],
    kots: [],
    pendingOrders: [],
    view: 'browse', // 'browse' | 'cart' | 'active' | 'closed'
    search: '',
    dietFilter: 'all',
    categoryId: 'all',
    cart: [],
    customerNote: '',
    modalType: null, // null | 'customize' | 'pin' | 'review' | 'undo'
    modalItem: null,
    modalDraft: null,
    pinDigits: '',
    pinError: '',
    pinBusy: false,
    pinPendingAction: 'review', // 'review' | 'tracker'
    pendingDispatch: null, // { idempotencyKey, items, note }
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
  var activeToasts = [];

  // --- Cart LocalStorage Persistence ---
  function loadCartFromStorage() {
    try {
      var raw = window.localStorage.getItem(CART_STORAGE_KEY);
      if (!raw) return;
      var parsed = JSON.parse(raw);
      if (parsed && Array.isArray(parsed.items)) {
        state.cart = parsed.items;
      }
      if (parsed && typeof parsed.note === 'string') {
        state.customerNote = parsed.note;
      }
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

  // --- Formatters ---
  function money(val) {
    var n = Number(val || 0);
    var sym = state.restaurant.currency_symbol || '₹';
    if (isNaN(n)) n = 0;
    return sym + n.toFixed(2).replace(/\.00$/, '');
  }

  function toastIconSvg(type) {
    if (type === 'success') {
      return '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.6" stroke-linecap="round" stroke-linejoin="round"><path d="m5 13 4 4L19 7"/></svg>';
    }
    if (type === 'error') {
      return '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 8v5"/><path d="M12 16h.01"/></svg>';
    }
    if (type === 'warning') {
      return ICONS.warn;
    }
    return '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="9"/><path d="M12 16v-4"/><path d="M12 8h.01"/></svg>';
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
      '<span class="toast-icon">' +
      toastIconSvg(type) +
      '</span><span class="toast-msg"></span>';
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
    for (var i = 0; i < lines.length; i++) {
      var l = lines[i];
      if (l.isVoided) continue;
      var addOnSum = (l.addOns || []).reduce(function (s, a) {
        return s + Number(a.price || 0);
      }, 0);
      var eff = Number(l.unitPrice || 0) + addOnSum;
      var lineSub = eff * Number(l.qty || 0);
      var gstPct =
        state.restaurant.gst_enabled_default === false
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
      count: count
    };
  }

  // --- API Calls ---
  function fetchTableMenu(attempt) {
    var retryIdx = typeof attempt === 'number' ? attempt : 0;
    if (!ROUTE.slug || !ROUTE.tableCode) {
      state.loading = false;
      state.loadError = 'Invalid table QR URL. Please scan the QR code at your table.';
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
        fetchTableMenu(retryIdx + 1);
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
        if (result && result.retry) {
          return scheduleInitialRetry();
        }
        state.loading = false;
        if (!result.ok) {
          state.loadError =
            (result.body && (result.body.detail || result.body.error)) ||
            'Unable to load table menu (' + result.status + ').';
          render();
          return false;
        }
        var data = result.body;
        state.hasLoadedMenu = true;
        state.loadError = '';
        setOffline('');
        if (data.restaurant) state.restaurant = data.restaurant;
        if (data.table) state.table = data.table;
        state.tableState = data.table_state || 'free';
        state.menuHidden = Boolean(data.menu_hidden);
        state.joined = Boolean(data.joined);
        state.sessionId = data.session_id || null;
        if (Array.isArray(data.categories)) state.categories = data.categories;
        if (Array.isArray(data.items)) state.items = data.items;
        if (state.joined) {
          if (Array.isArray(data.kots)) state.kots = data.kots;
          if (Array.isArray(data.pending_orders)) state.pendingOrders = data.pending_orders;
          startBackgroundPoll();
        } else {
          state.kots = [];
          state.pendingOrders = [];
          if (state.view === 'active') state.view = 'browse';
          startBackgroundPoll();
        }
        document.title =
          (state.restaurant.name || 'Menu') +
          ' · Table ' +
          (state.table.code || ROUTE.tableCode);
        render();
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
            'Unable to connect to restaurant menu. Please check your connection and retry.';
        } else {
          setOffline('Weak signal — retrying menu load...');
        }
        render();
        return false;
      });
  }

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
        setOffline('Signal interrupted — retrying live status...');
        return false;
      });
  }

  function handleRevokedOrClosed() {
    stopPolling();
    clearGuestToken();
    if (state.view === 'closed') return;
    fetchTableMenu().then(function (ok) {
      if (!ok) return;
      if (state.tableState === 'free' && (state.kots.length || state.pendingOrders.length)) {
        handleSessionClosed(null, 'Thank you for dining with us!');
      } else if (!state.joined && state.tableState === 'open') {
        toast('Table PIN was refreshed — enter the new 4-digit PIN to continue ordering.', {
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
      body: JSON.stringify({
        pin: pinCode,
        sig: TABLE_SIG || null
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
        state.pinBusy = false;
        if (!result.ok) {
          state.pinDigits = '';
          state.pinError =
            (result.body && (result.body.detail || result.body.error)) ||
            'Incorrect 4-digit table PIN.';
          if (result.status === 409) {
            fetchTableMenu();
          }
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

        // Reconnect WS so the new HttpOnly pg_guest_session cookie binds session_id on server
        reconnectWsWithCookie();
        fetchSessionSnapshot();

        toast('Table unlocked! Review your order before sending.', {
          type: 'success',
          duration: 3000
        });

        // NEVER auto-submit! Always advance cleanly to Review Sheet or Live Tracker
        if (state.pinPendingAction === 'review' && state.cart.length > 0) {
          openReviewModal();
        } else {
          closeModal();
          if (state.kots.length || state.pendingOrders.length) {
            state.view = 'active';
          }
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
          rem > 0 ? 'Sending to kitchen in ' + secs + 's...' : 'Sending to kitchen now...';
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
            (result.body && (result.body.detail || result.body.error)) ||
              'Bill is being prepared.',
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
        if (result.body && result.body.status === 'pending_waiter_approval' && result.body.pending_order) {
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
        else fetchTableMenu();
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
        fetchTableMenu();
        return;
      }
      if (msg.type === 'CONFIG_UPDATED') {
        Object.assign(state.restaurant, payload);
        if (state.tableState === 'free') fetchTableMenu();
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
        }
        if ((prev === 'free' || prev === 'preBooked') && nextState === 'open') {
          toast('Table ' + (state.table.code || ROUTE.tableCode) + ' is now open!', {
            type: 'success',
            duration: 3800
          });
          fetchTableMenu();
        } else if (nextState === 'free' && state.joined && state.view !== 'closed') {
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
        upsertKot(payload);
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
        // Explicit server revocation / session end — stop auto-reconnect loop cleanly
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
    if (state.modalType === 'review') {
      if (!state.cart.length) {
        closeModal();
        state.view = 'browse';
      }
      renderModal();
    }
    render();
  }

  function qtyInCartForItem(itemId) {
    return state.cart.reduce(function (sum, c) {
      return c.menuItemId === itemId ? sum + c.qty : sum;
    }, 0);
  }

  function proceedFromCartOrBrowse() {
    if (!state.cart.length) return;
    if (state.tableState === 'preBooked') {
      state.view = 'cart';
      render();
      toast('This table is currently reserved — please check with your server.', {
        type: 'warning',
        duration: 3400
      });
      return;
    }
    if (state.tableState === 'free') {
      state.view = 'cart';
      render();
      toast('Table is vacant — ask your server to open it to submit.', {
        type: 'warning',
        duration: 3400
      });
      return;
    }
    if (state.tableState === 'billing') {
      toast('Bill is being finalized — please ask your server to add items.', {
        type: 'warning'
      });
      return;
    }
    if (!state.joined) {
      openPinModal('review');
      return;
    }
    openReviewModal();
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
    toast('Added ' + item.name, { type: 'success' });
    render();
  }

  // --- Rendering ---
  function updateHeader() {
    document.getElementById('cafeName').textContent = state.restaurant.name || 'Dawatos Dining';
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
          var img = document.createElement('img');
          img.alt = state.restaurant.name || 'Restaurant logo';
          img.addEventListener('error', function () {
            lastRenderedLogo = '';
            brandMark.innerHTML = DEFAULT_BRAND_SVG;
          });
          img.src = logoUri;
          brandMark.appendChild(img);
        } else {
          brandMark.innerHTML = DEFAULT_BRAND_SVG;
        }
      }
    }
    document.getElementById('tableCode').textContent = state.table.code || ROUTE.tableCode || '---';
    document.getElementById('tableZone').textContent = state.table.zone || 'Main Hall';

    var conn = document.getElementById('connLabel');
    var dot = document.getElementById('headerDot');
    if (state.offlineMsg) {
      conn.textContent = 'Reconnecting...';
      dot.className = 'status-dot amber';
    } else if (state.view === 'closed') {
      conn.textContent = 'Session Closed';
      dot.className = 'status-dot crimson';
    } else if (state.joined) {
      conn.textContent = state.wsConnected ? 'Table Unlocked · Live' : 'Table Unlocked';
      dot.className = 'status-dot green';
    } else if (state.tableState === 'open') {
      conn.textContent = 'Table Open · PIN Ready';
      dot.className = 'status-dot amber';
    } else if (state.tableState === 'preBooked') {
      conn.textContent = 'Reserved';
      dot.className = 'status-dot amber';
    } else {
      conn.textContent = state.wsConnected ? 'Browse Mode · Live' : 'Browse Mode';
      dot.className = 'status-dot';
    }

    var strip = document.getElementById('modeStrip');
    if (state.joined && state.view !== 'closed') {
      strip.classList.remove('hidden');
      document.getElementById('modeStripText').textContent =
        'Table ' + (state.table.code || ROUTE.tableCode) + ' unlocked · Ready to order';
      document.getElementById('viewTrackerBtn').textContent =
        state.view === 'active' ? 'Menu' : 'Live KOTs';
    } else {
      strip.classList.add('hidden');
    }
  }

  function render() {
    updateHeader();
    var root = document.getElementById('appRoot');
    if (state.loading) {
      root.innerHTML =
        '<div class="card empty"><div class="pg-spin" aria-hidden="true"></div>' +
        '<p class="empty-title mt-2">Loading table menu...</p></div>';
    } else if (state.loadError) {
      root.innerHTML =
        '<div class="banner crimson"><div class="banner-lead">' +
        ICONS.warn +
        '<div><p class="banner-title">Menu Unavailable</p><p class="banner-sub">' +
        esc(state.loadError) +
        '</p></div></div></div>';
    } else if (state.view === 'cart') {
      root.innerHTML = renderCartView();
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

  function renderTableStateBanner() {
    if (state.tableState === 'preBooked') {
      var timeText = (state.table.pre_booked_time || '').trim();
      return (
        '<div class="banner amber" id="preBookedTableBanner">' +
        '<div class="banner-lead">' +
        '<span class="status-dot amber banner-dot-offset"></span>' +
        '<div><p class="banner-title">Table ' +
        esc(state.table.code || ROUTE.tableCode) +
        ' is Already Booked' +
        (timeText ? ' (' + esc(timeText) + ')' : '') +
        '</p>' +
        '<p class="banner-sub">This table is currently reserved. Please check with your server before ordering.</p></div>' +
        '</div>' +
        '<button type="button" class="btn btn-outline btn-sm" data-action="check-table">Refresh</button>' +
        '</div>'
      );
    }
    if (state.tableState === 'free') {
      return (
        '<div class="banner amber" id="vacantTableBanner">' +
        '<div class="banner-lead">' +
        '<span class="status-dot amber banner-dot-offset"></span>' +
        '<div><p class="banner-title">Menu Browse Mode — Table ' +
        esc(state.table.code || ROUTE.tableCode) +
        ' is vacant</p>' +
        '<p class="banner-sub">Your cart saves automatically on this phone. Ordering unlocks the moment your server opens your table.</p></div>' +
        '</div>' +
        '<button type="button" class="btn btn-outline btn-sm" data-action="check-table">Refresh</button>' +
        '</div>'
      );
    }
    if (state.tableState === 'billing') {
      return (
        '<div class="banner amber">' +
        '<div class="banner-lead">' +
        ICONS.receipt +
        '<div><p class="banner-title">Bill Prepared for Table ' +
        esc(state.table.code || ROUTE.tableCode) +
        '</p>' +
        '<p class="banner-sub">Please ask your server if you need to add anything else.</p></div>' +
        '</div></div>'
      );
    }
    if (!state.joined) {
      return (
        '<div class="banner teal" id="openPinBanner">' +
        '<div class="banner-lead">' +
        ICONS.lock +
        '<div><p class="banner-title">Table ' +
        esc(state.table.code || ROUTE.tableCode) +
        ' is open!</p>' +
        '<p class="banner-sub">Ask your server for your 4-digit Table PIN to send orders straight to the kitchen.</p></div>' +
        '</div>' +
        '<button type="button" class="btn btn-primary btn-sm" data-action="open-pin">Enter PIN</button>' +
        '</div>'
      );
    }
    return '';
  }

  function renderBrowseView() {
    var topBanner = renderTableStateBanner();
    if (state.menuHidden && (state.tableState === 'free' || state.tableState === 'preBooked')) {
      return (
        topBanner +
        '<div class="card empty">' +
        '<div class="empty-icon">' +
        ICONS.lock +
        '</div>' +
        '<p class="empty-title">Waiting for Server to Open Table ' +
        esc(state.table.code || ROUTE.tableCode) +
        '</p>' +
        '<p class="empty-sub">The menu appears automatically once your table is seated.</p>' +
        '<button type="button" class="btn btn-outline mt-3" data-action="check-table">' +
        ICONS.refresh +
        'Check Status</button>' +
        '</div>'
      );
    }

    var searchHtml =
      '<div class="search-wrap">' +
      ICONS.search +
      '<input id="searchInput" class="search-input" type="search" placeholder="Search dishes, beverages..." value="' +
      esc(state.search) +
      '">' +
      '<button type="button" id="searchClearBtn" class="search-clear' +
      (state.search ? '' : ' hidden') +
      '" data-action="clear-search" aria-label="Clear search">' +
      ICONS.x +
      '</button></div>';

    var dietRow =
      '<div class="chip-row">' +
      dietPill('all', 'All', '') +
      dietPill('veg', 'Veg', 'veg') +
      dietPill('nonVeg', 'Non-Veg', 'nonveg') +
      dietPill('egg', 'Egg', 'egg') +
      '</div>';

    var catRow =
      '<div class="chip-row">' +
      '<button type="button" class="pill cat ' +
      (state.categoryId === 'all' ? 'active' : '') +
      '" data-cat="all">All Menu</button>' +
      state.categories
        .map(function (c) {
          return (
            '<button type="button" class="pill cat ' +
            (state.categoryId === c.id ? 'active' : '') +
            '" data-cat="' +
            esc(c.id) +
            '">' +
            esc(c.name) +
            '</button>'
          );
        })
        .join('') +
      '</div>';

    return (
      topBanner +
      searchHtml +
      dietRow +
      catRow +
      '<div id="menuListContainer">' +
      renderMenuListHtml() +
      '</div>'
    );
  }

  function renderMenuListHtml() {
    var q = state.search.trim().toLowerCase();
    var filtered = state.items.filter(function (item) {
      if (state.dietFilter !== 'all' && item.dietary_type !== state.dietFilter) return false;
      if (state.categoryId !== 'all' && item.category_id !== state.categoryId) return false;
      if (q) {
        var hay = (item.name + ' ' + (item.description || '')).toLowerCase();
        if (hay.indexOf(q) === -1) return false;
      }
      return true;
    });

    if (!filtered.length) {
      return (
        '<div class="card empty"><div class="empty-icon">' +
        ICONS.search +
        '</div><p class="empty-title">No matching dishes</p>' +
        '<p class="empty-sub">Try clearing your search or dietary filter.</p></div>'
      );
    }
    return '<div class="menu-grid">' + filtered.map(renderDishCard).join('') + '</div>';
  }

  function dietPill(val, label, cls) {
    var active = state.dietFilter === val ? 'active' : '';
    var dot = val === 'all' ? '' : '<span class="diet ' + safeDiet(val) + '"></span>';
    return (
      '<button type="button" class="pill ' +
      cls +
      ' ' +
      active +
      '" data-diet="' +
      esc(val) +
      '">' +
      dot +
      esc(label) +
      '</button>'
    );
  }

  function renderDishCard(item) {
    var soldOut = item.is_available === false;
    var variants = item.variants || [];
    var addOns = item.add_ons || [];
    var hasCustom = variants.length > 0 || addOns.length > 0;
    var inCartQty = qtyInCartForItem(item.id);
    var minPrice = item.price;
    if (variants.length) {
      minPrice = variants.reduce(function (m, v) {
        return Math.min(m, Number(v.price || 0));
      }, Number(variants[0].price || 0));
    }

    var actionHtml = '';
    if (soldOut) {
      actionHtml = '<span class="badge crimson">Sold out</span>';
    } else if (inCartQty > 0 && !hasCustom) {
      actionHtml =
        '<div class="stepper">' +
        '<button type="button" data-qty-item="' +
        esc(item.id) +
        '" data-delta="-1" aria-label="Decrease">' +
        ICONS.minus +
        '</button>' +
        '<span class="mono">' +
        inCartQty +
        '</span>' +
        '<button type="button" data-qty-item="' +
        esc(item.id) +
        '" data-delta="1" aria-label="Increase">' +
        ICONS.plus +
        '</button>' +
        '</div>';
    } else {
      var btnLabel = hasCustom ? (inCartQty > 0 ? 'Add +' + inCartQty : 'Customize') : 'Add';
      actionHtml =
        '<button type="button" class="btn-add" data-add-item="' +
        esc(item.id) +
        '">' +
        ICONS.plus +
        esc(btnLabel) +
        '</button>';
    }

    var badges = '<span class="diet ' + safeDiet(item.dietary_type) + '"></span>';
    if (item.is_best_seller) badges += '<span class="badge brand">Best Seller</span>';
    if (hasCustom) badges += '<span class="badge">Customizable</span>';

    return (
      '<article class="dish-card ' +
      (soldOut ? 'soldout' : '') +
      '">' +
      '<div>' +
      '<div class="dish-meta">' +
      badges +
      '</div>' +
      '<h3 class="dish-name">' +
      esc(item.name) +
      '</h3>' +
      (item.description ? '<p class="dish-desc">' + esc(item.description) + '</p>' : '') +
      '</div>' +
      '<div class="dish-foot">' +
      '<div>' +
      '<div class="dish-price mono">' +
      (variants.length > 1 ? 'From ' : '') +
      esc(money(minPrice)) +
      '</div>' +
      '<div class="dish-prep">' +
      ICONS.clock +
      ' ' +
      esc(item.prep_time_minutes || 12) +
      ' min</div>' +
      '</div>' +
      actionHtml +
      '</div></article>'
    );
  }

  function renderCartView() {
    var totals = computeCartTotals(state.cart);
    var header =
      '<div class="view-header">' +
      '<button type="button" class="btn btn-outline btn-sm" data-action="go-browse">' +
      ICONS.back +
      'Menu</button>' +
      '<h2 class="view-title">Your Cart</h2>' +
      '<span class="badge brand mono">' +
      esc(state.table.code || ROUTE.tableCode) +
      '</span>' +
      '</div>';

    if (!state.cart.length) {
      return (
        header +
        '<div class="card empty"><div class="empty-icon">' +
        ICONS.bag +
        '</div><p class="empty-title">Your cart is empty</p>' +
        '<p class="empty-sub mb-2">Add dishes from the menu to get started.</p>' +
        '<button type="button" class="btn btn-primary" data-action="go-browse">Browse Menu</button></div>'
      );
    }

    var linesHtml = state.cart
      .map(function (c) {
        var aoText = (c.addOns || [])
          .map(function (a) {
            return a.name;
          })
          .join(', ');
        var subParts = [];
        if (c.variantName) subParts.push(c.variantName);
        if (aoText) subParts.push('+' + aoText);
        var lineEff =
          Number(c.unitPrice || 0) +
          (c.addOns || []).reduce(function (s, a) {
            return s + Number(a.price || 0);
          }, 0);
        var ptHtml =
          Array.isArray(c.prepTags) && c.prepTags.length
            ? '<div class="prep-pill-list">' +
              c.prepTags
                .map(function (t) {
                  return '<span class="prep-pill">' + esc(t) + '</span>';
                })
                .join('') +
              '</div>'
            : '';
        return (
          '<div class="cart-item">' +
          '<div class="cart-item-info">' +
          '<div class="flex-row-gap"><span class="diet ' +
          safeDiet(c.dietaryType) +
          '"></span><strong class="cart-item-name">' +
          esc(c.name) +
          '</strong></div>' +
          (subParts.length ? '<div class="cart-item-sub">' + esc(subParts.join(' · ')) + '</div>' : '') +
          ptHtml +
          (c.notes ? '<div class="cart-item-note">Note: ' + esc(c.notes) + '</div>' : '') +
          '<div class="mono cart-item-price">' +
          esc(money(lineEff * c.qty)) +
          '</div></div>' +
          '<div class="stepper">' +
          '<button type="button" data-qty-key="' +
          esc(c.key) +
          '" data-delta="-1" aria-label="Remove one">' +
          (c.qty === 1 ? ICONS.trash : ICONS.minus) +
          '</button>' +
          '<span class="mono">' +
          c.qty +
          '</span>' +
          '<button type="button" data-qty-key="' +
          esc(c.key) +
          '" data-delta="1" aria-label="Add one">' +
          ICONS.plus +
          '</button>' +
          '</div></div>'
        );
      })
      .join('');

    var ctaHtml = '';
    if (state.tableState === 'free' || state.tableState === 'preBooked') {
      ctaHtml =
        '<div class="review-warning">' +
        ICONS.warn +
        '<span>' +
        (state.tableState === 'preBooked'
          ? 'Table ' + esc(state.table.code || ROUTE.tableCode) + ' is currently reserved — please check with your server.'
          : 'Your cart is saved — ask your server to open Table ' +
            esc(state.table.code || ROUTE.tableCode) +
            ' before placing your order.') +
        '</span></div>' +
        '<button type="button" class="btn btn-outline btn-block" data-action="check-table">' +
        ICONS.refresh +
        'Check Table Status</button>';
    } else if (!state.joined) {
      ctaHtml =
        '<button type="button" class="btn btn-primary btn-block" id="cartContinueBtn">' +
        ICONS.lock +
        'Enter Table PIN & Review Order</button>';
    } else {
      ctaHtml =
        '<button type="button" class="btn btn-primary btn-block" id="cartContinueBtn">' +
        ICONS.check +
        'Review & Confirm Order · ' +
        esc(money(totals.total)) +
        '</button>';
    }

    return (
      header +
      '<div class="card">' +
      linesHtml +
      '</div>' +
      '<div class="card">' +
      '<label for="tableNoteInput" class="option-label">Kitchen Note (Optional)</label>' +
      '<textarea id="tableNoteInput" class="note-input" rows="2" placeholder="Less spicy, serve starters first, allergies...">' +
      esc(state.customerNote) +
      '</textarea>' +
      '</div>' +
      '<div class="card">' +
      '<div class="summary-row"><span>Subtotal</span><span class="mono">' +
      esc(money(totals.subtotal)) +
      '</span></div>' +
      '<div class="summary-row"><span>Estimated GST</span><span class="mono">' +
      esc(money(totals.tax)) +
      '</span></div>' +
      '<div class="summary-row total"><span>Estimated Total</span><span class="mono">' +
      esc(money(totals.total)) +
      '</span></div>' +
      '<div class="mt-3">' +
      ctaHtml +
      '</div></div>'
    );
  }

  function renderActiveSessionView() {
    var canSelfOrder =
      state.joined &&
      state.tableState === 'open' &&
      state.restaurant.enable_customer_self_order !== false;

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
      '">' +
      '<div class="banner-lead">' +
      ICONS.check +
      '<div><p class="banner-title">' +
      (state.tableState === 'billing'
        ? 'Bill Prepared — Awaiting Settlement'
        : 'Table ' + esc(state.table.code || ROUTE.tableCode) + ' Active') +
      '</p><p class="banner-sub">Live kitchen updates appear automatically below.</p></div>' +
      '</div>' +
      '<button type="button" class="icon-btn" data-action="check-status" aria-label="Refresh status" ' +
      (state.checkingStatus ? 'disabled' : '') +
      '>' +
      (state.checkingStatus ? '<span class="pg-spin"></span>' : ICONS.refresh) +
      '</button></div>';

    var orderMore = canSelfOrder
      ? '<button type="button" class="btn btn-primary btn-block" data-action="order-more">' +
        ICONS.plus +
        'Add More Dishes</button>'
      : '<div class="card text-muted">' +
        (state.tableState === 'billing'
          ? 'Your bill has been prepared. Ask your waiter to add items.'
          : 'Self-ordering is currently paused. Ask your server for assistance.') +
        '</div>';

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
          (isRej ? 'Order Declined by Server' : 'Awaiting Waiter Approval') +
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
      : '<div class="card empty"><p class="empty-title">No kitchen tickets yet</p>' +
        '<p class="empty-sub">Your orders will appear here live once sent to the kitchen.</p></div>';

    var billCard = allLines.length
      ? '<div class="card">' +
        '<div class="summary-row"><span>Running Subtotal</span><span class="mono">' +
        esc(money(totals.subtotal)) +
        '</span></div>' +
        '<div class="summary-row"><span>Estimated GST</span><span class="mono">' +
        esc(money(totals.tax)) +
        '</span></div>' +
        '<div class="summary-row total"><span>Current Order Estimate</span><span class="mono">' +
        esc(money(totals.total)) +
        '</span></div></div>'
      : '';

    return (
      banner +
      orderMore +
      pendingHtml +
      '<h3 class="menu-section-title">Live KOT Tracker</h3>' +
      kotHtml +
      billCard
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
    var srcLabel = kot.source === 'customerSelfOrder' ? 'Self-Order' : 'Staff';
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
              return (
                '<span class="progress-step-label ' +
                lCls +
                '"><span class="progress-node"></span>' +
                stepNames[i] +
                '</span>'
              );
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
        var pTags =
          Array.isArray(it.prepTags) && it.prepTags.length
            ? ' [' + it.prepTags.join(', ') + ']'
            : '';
        return (
          '<div class="kot-line">' +
          '<div class="kot-line-left">' +
          '<span class="diet ' +
          safeDiet(it.dietaryType) +
          '"></span>' +
          '<span class="kot-qty mono">' +
          esc(it.qty) +
          '×</span>' +
          '<div class="kot-line-text">' +
          '<div>' +
          esc(it.name) +
          (it.variantName ? ' (' + esc(it.variantName) + ')' : '') +
          (ao ? ' · +' + esc(ao) : '') +
          esc(pTags) +
          '</div>' +
          (it.notes ? '<div class="kot-item-note">Note: ' + esc(it.notes) + '</div>' : '') +
          '</div></div>' +
          (it.isServed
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
      '<div class="flex-row-gap">' +
      '<strong class="mono kot-num">' +
      esc(kot.kot_number || 'KOT') +
      '</strong><span class="badge">' +
      esc(srcLabel) +
      '</span></div>' +
      '<span class="badge ' +
      badgeCls +
      '">' +
      esc(stLabel) +
      '</span></div>' +
      '<div class="kot-body">' +
      lines +
      (kot.notes ? '<div class="cart-item-note">Note: ' + esc(kot.notes) + '</div>' : '') +
      prog +
      '</div></div>'
    );
  }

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
          '<div class="kot-line">' +
          '<div class="kot-line-left"><span class="kot-qty mono">' +
          esc(it.qty) +
          '×</span><span>' +
          esc(it.name) +
          (it.variantName ? ' (' + esc(it.variantName) + ')' : '') +
          '</span></div><span class="mono">' +
          esc(money((Number(it.unitPrice || 0) + addOnSum) * Number(it.qty || 1))) +
          '</span></div>'
        );
      })
      .join('');

    return (
      '<div class="card-dark receipt-hero">' +
      '<div class="receipt-icon-ring">' +
      ICONS.receipt +
      '</div>' +
      '<h2 class="receipt-title">Session Settled — Thank You!</h2>' +
      '<p class="receipt-sub">' +
      esc(sum.reason) +
      '</p>' +
      (sum.billNumber
        ? '<div class="badge brand mt-2"><span class="mono">Receipt ' +
          esc(sum.billNumber) +
          ' · Table ' +
          esc(sum.tableCode) +
          '</span></div>'
        : '') +
      '</div>' +
      (linesHtml
        ? '<div class="card"><h3 class="sheet-title mb-2">Digital Receipt Summary</h3>' +
          '<div class="flex-col-gap">' +
          linesHtml +
          '</div>' +
          '<div class="summary-row mt-2"><span>Subtotal</span><span class="mono">' +
          esc(money(sum.subtotal)) +
          '</span></div>' +
          (sum.discount > 0
            ? '<div class="summary-row"><span>Discount</span><span class="mono">-' +
              esc(money(sum.discount)) +
              '</span></div>'
            : '') +
          (sum.cgst > 0 || sum.sgst > 0
            ? '<div class="summary-row"><span>CGST + SGST</span><span class="mono">' +
              esc(money(sum.cgst + sum.sgst)) +
              '</span></div>'
            : '<div class="summary-row"><span>Estimated GST</span><span class="mono">' +
              esc(money(sum.tax)) +
              '</span></div>') +
          '<div class="summary-row total"><span>Paid Total' +
          (sum.paymentMode ? ' (' + esc(sum.paymentMode.toUpperCase()) + ')' : '') +
          '</span><span class="mono">' +
          esc(money(sum.grandTotal)) +
          '</span></div></div>'
        : '') +
      '<button type="button" class="btn btn-primary btn-block" data-action="start-fresh">Browse Menu Again</button>'
    );
  }

  function renderStickyCartBar() {
    var wrap = document.getElementById('cartBarWrap');
    var totals = computeCartTotals(state.cart);
    if (state.view !== 'browse' || totals.count === 0) {
      wrap.classList.add('hidden');
      wrap.innerHTML = '';
      return;
    }
    var isVacant = state.tableState === 'free' || state.tableState === 'preBooked';
    wrap.classList.remove('hidden');
    wrap.innerHTML =
      '<button type="button" class="cart-bar-btn' +
      (isVacant ? ' vacant' : '') +
      '" id="stickyCartBtn">' +
      '<div class="cart-bar-left">' +
      '<span class="cart-count-pill mono">' +
      totals.count +
      '</span>' +
      '<span>' +
      (isVacant ? 'View Saved Cart' : state.joined ? 'Review & Send Order' : 'Review & Unlock PIN') +
      '</span></div>' +
      '<div class="cart-bar-right"><span class="mono">' +
      esc(money(totals.total)) +
      '</span>' +
      ICONS.chevron +
      '</div></button>';

    var btn = document.getElementById('stickyCartBtn');
    if (btn) btn.addEventListener('click', proceedFromCartOrBrowse);
  }

  // --- Modal Renderers ---
  function renderModal() {
    var root = document.getElementById('modalRoot');
    if (!root) return;
    if (state.modalType === 'customize') {
      renderCustomizeModal(root);
    } else if (state.modalType === 'pin') {
      renderPinModal(root);
    } else if (state.modalType === 'review') {
      renderReviewModal(root);
    } else if (state.modalType === 'undo') {
      renderUndoModal(root);
    } else {
      root.innerHTML = '';
    }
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
        ? '<div class="option-group"><div class="option-label">Choose Portion / Variant</div>' +
          item.variants
            .map(function (v) {
              var sel = draft.variantName === v.name;
              return (
                '<label class="option-row ' +
                (sel ? 'selected' : '') +
                '">' +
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
        ? '<div class="option-group"><div class="option-label">Add-Ons (Optional)</div>' +
          item.add_ons
            .map(function (a) {
              var sel = draft.addOns.some(function (x) {
                return x.name === a.name;
              });
              return (
                '<label class="option-row ' +
                (sel ? 'selected' : '') +
                '">' +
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
      '</div>' +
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
      '<div class="sheet-head">' +
      '<div>' +
      '<div class="flex-row-gap mb-1"><span class="diet ' +
      safeDiet(item.dietary_type) +
      '"></span><span class="text-muted">' +
      esc(item.prep_time_minutes || 12) +
      ' min prep</span></div>' +
      '<h3 class="sheet-title">' +
      esc(item.name) +
      '</h3>' +
      (item.description ? '<p class="sheet-subtitle">' + esc(item.description) + '</p>' : '') +
      '</div>' +
      '<button type="button" class="icon-btn" id="modalCloseBtn" aria-label="Close">' +
      ICONS.x +
      '</button></div>' +
      '<div class="sheet-body">' +
      variantsHtml +
      addOnsHtml +
      prepTagsHtml +
      '<div class="option-group"><div class="option-label">Item Note (Optional)</div>' +
      '<input id="modalNoteInput" class="note-input" type="text" placeholder="e.g., No onion, extra crispy..." value="' +
      esc(draft.notes) +
      '"></div></div>' +
      '<div class="sheet-foot"><div class="modal-footer-actions">' +
      '<div class="stepper">' +
      '<button type="button" id="modalMinus" aria-label="Decrease">' +
      ICONS.minus +
      '</button>' +
      '<span class="mono">' +
      draft.qty +
      '</span>' +
      '<button type="button" id="modalPlus" aria-label="Increase">' +
      ICONS.plus +
      '</button></div>' +
      '<button type="button" class="btn btn-primary flex-1" id="modalConfirmBtn">Add Item · <span class="mono">' +
      esc(money(total)) +
      '</span></button></div></div></div></div>';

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
      draft.qty++;
      renderModal();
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
          return (
            '<button type="button" class="pin-key muted" data-pin-key="back" aria-label="Backspace">' +
            ICONS.back +
            '</button>'
          );
        }
        return (
          '<button type="button" class="pin-key mono" data-pin-key="' + k + '">' + k + '</button>'
        );
      })
      .join('');

    root.innerHTML =
      '<div class="overlay" id="modalOverlay">' +
      '<div class="sheet" role="dialog" aria-modal="true" aria-labelledby="pinDialogTitle">' +
      '<div class="sheet-head">' +
      '<div>' +
      '<h3 class="sheet-title" id="pinDialogTitle">Enter 4-Digit Table PIN</h3>' +
      '<p class="sheet-subtitle">Ask your server for Table ' +
      esc(state.table.code || ROUTE.tableCode) +
      "'s live PIN to unlock ordering.</p>" +
      '</div>' +
      '<button type="button" class="icon-btn" id="modalCloseBtn" aria-label="Close">' +
      ICONS.x +
      '</button></div>' +
      '<div class="sheet-body">' +
      '<div class="pin-dots-wrap">' +
      '<div class="pin-dots" aria-hidden="true">' +
      slotsHtml +
      '</div>' +
      '<input id="pinDirectInput" class="pin-direct-input" type="password" inputmode="numeric" pattern="[0-9]*" maxlength="4" autocomplete="one-time-code" aria-label="4-digit table PIN" value="' +
      esc(state.pinDigits) +
      '" ' +
      (state.pinBusy ? 'disabled' : '') +
      '>' +
      '</div>' +
      '<div class="pin-error-box" id="pinErrorMsg" role="alert">' +
      esc(state.pinError) +
      '</div>' +
      '<div class="pin-keypad">' +
      keypadHtml +
      '</div></div></div></div>';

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
        if (cleaned.length === 4) {
          submitPinJoin(cleaned);
        }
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
        if (state.pinDigits.length === 4) {
          submitPinJoin(state.pinDigits);
        }
      });
    });
  }

  function renderReviewModal(root) {
    var totals = computeCartTotals(state.cart);
    var linesHtml = state.cart
      .map(function (c) {
        var aoText = (c.addOns || [])
          .map(function (a) {
            return a.name;
          })
          .join(', ');
        var subParts = [];
        if (c.variantName) subParts.push(c.variantName);
        if (aoText) subParts.push('+' + aoText);
        var lineEff =
          Number(c.unitPrice || 0) +
          (c.addOns || []).reduce(function (s, a) {
            return s + Number(a.price || 0);
          }, 0);
        var tagMeta = prepTagMetaForMenuItem(c.menuItemId);
        var revTagsHtml =
          '<div class="prep-chip-row">' +
          tagMeta.options
            .map(function (tag) {
              var active = Array.isArray(c.prepTags) && c.prepTags.indexOf(tag) !== -1;
              return (
                '<button type="button" class="prep-chip ' +
                (active ? 'active' : '') +
                '" data-rev-tag-key="' +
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
          '<div class="cart-item">' +
          '<div class="cart-item-info">' +
          '<div class="flex-row-gap"><span class="diet ' +
          safeDiet(c.dietaryType) +
          '"></span><strong class="cart-item-name">' +
          esc(c.name) +
          '</strong></div>' +
          (subParts.length ? '<div class="cart-item-sub">' + esc(subParts.join(' · ')) + '</div>' : '') +
          revTagsHtml +
          (c.notes ? '<div class="cart-item-note">Note: ' + esc(c.notes) + '</div>' : '') +
          '<div class="mono cart-item-price">' +
          esc(money(lineEff * c.qty)) +
          '</div></div>' +
          '<div class="stepper">' +
          '<button type="button" data-rev-key="' +
          esc(c.key) +
          '" data-delta="-1" aria-label="Remove one">' +
          (c.qty === 1 ? ICONS.trash : ICONS.minus) +
          '</button>' +
          '<span class="mono">' +
          c.qty +
          '</span>' +
          '<button type="button" data-rev-key="' +
          esc(c.key) +
          '" data-delta="1" aria-label="Add one">' +
          ICONS.plus +
          '</button>' +
          '</div></div>'
        );
      })
      .join('');

    var existingItems = [];
    for (var i = 0; i < state.kots.length; i++) {
      var k = state.kots[i];
      if (k.status === 'voided') continue;
      (k.items || []).forEach(function (it) {
        if (!it.isVoided) existingItems.push(it);
      });
    }
    var groupBoxHtml = existingItems.length
      ? '<details class="group-orders-box"><summary><span>Already ordered on Table ' +
        esc(state.table.code || ROUTE.tableCode) +
        ' (' +
        existingItems.length +
        ' items)</span><span class="badge">' +
        state.kots.length +
        ' KOT</span></summary>' +
        '<div class="group-orders-list">' +
        existingItems
          .map(function (it) {
            return (
              '<div class="kot-line"><span>' +
              esc(it.qty) +
              '× ' +
              esc(it.name) +
              (it.variantName ? ' (' + esc(it.variantName) + ')' : '') +
              '</span></div>'
            );
          })
          .join('') +
        '</div></details>'
      : '';

    var needsWaiterApproval =
      Boolean(state.restaurant.require_waiter_qr_approval) ||
      totals.total > Number(state.restaurant.high_ticket_verify_threshold || 3000);

    root.innerHTML =
      '<div class="overlay" id="modalOverlay">' +
      '<div class="sheet" role="dialog" aria-modal="true" aria-labelledby="reviewDialogTitle">' +
      '<div class="sheet-head">' +
      '<div>' +
      '<h3 class="sheet-title" id="reviewDialogTitle">Check Your Order</h3>' +
      '<p class="sheet-subtitle">Table ' +
      esc(state.table.code || ROUTE.tableCode) +
      ' · ' +
      totals.count +
      ' item(s)</p>' +
      '</div>' +
      '<button type="button" class="icon-btn" id="modalCloseBtn" aria-label="Close">' +
      ICONS.x +
      '</button></div>' +
      '<div class="sheet-body">' +
      '<div class="card">' +
      linesHtml +
      '</div>' +
      groupBoxHtml +
      '<div class="option-group"><label for="reviewNoteInput" class="option-label">Kitchen Note (Optional)</label>' +
      '<textarea id="reviewNoteInput" class="note-input" rows="2" placeholder="Less spicy, allergies, cutlery...">' +
      esc(state.customerNote) +
      '</textarea></div>' +
      '<div class="summary-row"><span>Subtotal</span><span class="mono">' +
      esc(money(totals.subtotal)) +
      '</span></div>' +
      '<div class="summary-row"><span>Estimated GST</span><span class="mono">' +
      esc(money(totals.tax)) +
      '</span></div>' +
      '<div class="summary-row total"><span>Order Total</span><span class="mono">' +
      esc(money(totals.total)) +
      '</span></div>' +
      '<div class="review-warning">' +
      ICONS.warn +
      '<span>Once sent to the kitchen, orders cannot be cancelled.' +
      (needsWaiterApproval
        ? ' This order requires quick waiter confirmation before cooking starts.'
        : '') +
      '</span></div></div>' +
      '<div class="sheet-foot">' +
      '<div class="flex-row-gap">' +
      '<button type="button" class="btn btn-outline" id="reviewBackBtn">Add More</button>' +
      '<button type="button" class="btn btn-primary flex-1" id="reviewConfirmBtn">' +
      ICONS.check +
      'Confirm &amp; Send · ' +
      esc(money(totals.total)) +
      '</button>' +
      '</div></div></div></div>';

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

    root.querySelectorAll('[data-rev-tag-key]').forEach(function (el) {
      el.addEventListener('click', function () {
        var cKey = el.getAttribute('data-rev-tag-key');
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
        renderModal();
      });
    });

    var noteEl = document.getElementById('reviewNoteInput');
    if (noteEl) {
      noteEl.addEventListener('input', function (e) {
        state.customerNote = e.target.value;
        saveCartToStorage();
      });
    }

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
      '<div class="undo-count-ring" id="undoSecondsLabel">' +
      secs +
      's</div>' +
      '<h3 class="sheet-title" id="undoDialogTitle">' +
      (busy ? 'Dispatching to Kitchen...' : 'Sending to Kitchen...') +
      '</h3>' +
      '<p class="sheet-subtitle" id="undoCountdownText">' +
      (busy
        ? 'Confirming kitchen ticket with server...'
        : 'Sending to kitchen in ' + secs + 's... Tap Cancel & Edit if you forgot anything.') +
      '</p>' +
      '<progress id="undoProgressBar" class="undo-progress" max="' +
      UNDO_WINDOW_MS +
      '" value="' +
      rem +
      '"></progress>' +
      '<div class="undo-actions">' +
      '<button type="button" class="btn btn-outline flex-1" id="undoCancelBtn" ' +
      (busy ? 'disabled' : '') +
      '>Cancel &amp; Edit</button>' +
      '<button type="button" class="btn btn-primary flex-1" id="undoSendNowBtn" ' +
      (busy ? 'disabled' : '') +
      '>' +
      (busy ? '<span class="pg-spin"></span>Sending...' : ICONS.check + 'Send Now') +
      '</button>' +
      '</div></div></div></div>';

    var cancelBtn = document.getElementById('undoCancelBtn');
    if (cancelBtn) cancelBtn.addEventListener('click', cancelUndoAndReturnToReview);
    var sendNowBtn = document.getElementById('undoSendNowBtn');
    if (sendNowBtn) sendNowBtn.addEventListener('click', dispatchOrderToCloud);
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
      noteEl.addEventListener('input', function (e) {
        state.customerNote = e.target.value;
        saveCartToStorage();
      });
    }

    var cartContinueBtn = document.getElementById('cartContinueBtn');
    if (cartContinueBtn) {
      cartContinueBtn.addEventListener('click', proceedFromCartOrBrowse);
    }

    root.querySelectorAll('[data-action]').forEach(function (el) {
      el.addEventListener('click', function () {
        var act = el.getAttribute('data-action');
        if (act === 'clear-search') {
          state.search = '';
          render();
        } else if (act === 'go-browse' || act === 'order-more') {
          state.view = 'browse';
          render();
          window.scrollTo(0, 0);
        } else if (act === 'open-pin') {
          openPinModal(state.cart.length ? 'review' : 'tracker');
        } else if (act === 'check-table') {
          toast('Checking table status...');
          fetchTableMenu();
        } else if (act === 'check-status') {
          if (state.checkingStatus) return;
          state.checkingStatus = true;
          render();
          var done = function () {
            state.checkingStatus = false;
            render();
          };
          fetchSessionSnapshot().then(done, done);
        } else if (act === 'start-fresh') {
          state.closedSummary = null;
          state.kots = [];
          state.pendingOrders = [];
          state.joined = false;
          state.sessionId = null;
          clearCartStorage();
          state.view = 'browse';
          fetchTableMenu();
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
  }

  // Global Header & Retry Listeners
  document.getElementById('netRetryBtn').addEventListener('click', function () {
    if (state.retryingNet) return;
    state.retryingNet = true;
    var retryBtn = document.getElementById('netRetryBtn');
    retryBtn.disabled = true;
    retryBtn.innerHTML = '<span class="pg-spin"></span>Retrying...';
    var p1 = fetchTableMenu();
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
    if (state.joined) {
      state.view = state.view === 'active' ? 'browse' : 'active';
      render();
    } else if (state.tableState === 'open') {
      openPinModal('tracker');
    } else {
      fetchTableMenu();
    }
  });

  // --- Theme Switching ---
  function getCurrentTheme() {
    return document.documentElement.getAttribute('data-theme') === 'light' ? 'light' : 'dark';
  }

  function applyTheme(theme, persist) {
    var resolved = theme === 'light' ? 'light' : 'dark';
    document.documentElement.setAttribute('data-theme', resolved);
    var meta = document.getElementById('pgThemeColorMeta');
    if (meta) meta.setAttribute('content', resolved === 'light' ? '#F2F2F7' : '#000000');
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

  function toggleTheme() {
    if (state.themeTransitioning) return;
    var nextTheme = getCurrentTheme() === 'dark' ? 'light' : 'dark';
    var reduced =
      window.matchMedia && window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    if (reduced || typeof document.startViewTransition !== 'function') {
      applyTheme(nextTheme, true);
      return;
    }
    state.themeTransitioning = true;
    try {
      var tr = document.startViewTransition(function () {
        applyTheme(nextTheme, true);
      });
      if (tr && tr.finished) {
        tr.finished.then(
          function () {
            state.themeTransitioning = false;
          },
          function () {
            state.themeTransitioning = false;
          }
        );
      } else {
        state.themeTransitioning = false;
      }
    } catch (_) {
      state.themeTransitioning = false;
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
        fetchTableMenu();
        connectWs();
      });
  }

  loadGuestConfigAndBoot();
})();
