(function () {
  'use strict';

  const FIREBASE_PROJECT_ID = 'plategrid-live-menu-2026';
  const FIRESTORE_LIVE_MENU_URL =
    'https://firestore.googleapis.com/v1/projects/' +
    FIREBASE_PROJECT_ID +
    '/databases/(default)/documents/menus/live';
  const STORAGE_MENU_CACHE = 'plategrid_live_menu_cache_v1';
  const STORAGE_CART_KEY = 'plategrid_live_cart_v1';
  const STORAGE_THEME_KEY = 'plategrid_live_theme_v1';

  const state = {
    restaurant: {
      name: 'Dawatos Restaurant',
      tagline: '',
      address: '',
      phone: '',
      email: '',
      website: '',
      gstin: '',
      logoBase64: '',
      currencySymbol: '₹',
      gstEnabledByDefault: true,
      defaultGstPercent: 5.0,
      billFooterNote: ''
    },
    categories: [],
    items: [],
    tables: [],
    hideUnavailable: false,
    menuVersion: 0,
    pushedAt: null,
    selectedTableCode: '',
    dismissedPreBookedForCode: '',
    searchQuery: '',
    dietFilter: 'all',
    selectedCategoryId: 'all',
    cart: [], // { key, itemId, name, dietaryType, basePrice, variantName, addOns: [{name,price}], unitPrice, gstPercent, qty, note }
    orderNote: '',
    activeOrderRef: '',
    activeQrPayload: '',
    customizingItem: null,
    customVariantName: null,
    customAddOnNames: new Set(),
    customQty: 1
  };

  const els = {};

  function qs(id) {
    return document.getElementById(id);
  }

  function initElements() {
    [
      'brand-mark', 'restaurant-logo-img', 'brand-default-icon',
      'restaurant-name', 'restaurant-meta', 'restaurant-contact-footer',
      'table-pill-btn', 'table-pill-label',
      'prebooked-overlay', 'prebooked-title', 'prebooked-desc', 'prebooked-details',
      'prebooked-available-wrap', 'prebooked-available-list',
      'prebooked-refresh-btn', 'prebooked-browse-btn',
      'prebooked-inline-banner', 'prebooked-inline-title', 'prebooked-inline-sub',
      'prebooked-inline-switch-btn',
      'refresh-btn', 'theme-btn', 'theme-icon-sun', 'theme-icon-moon', 'theme-color-meta',
      'status-banner', 'search-input', 'search-clear-btn', 'category-tabs',
      'loading-state', 'empty-state', 'empty-title', 'empty-message', 'empty-action-btn',
      'menu-sections', 'menu-version-label',
      'floating-cart-bar', 'open-cart-btn', 'cart-bar-count', 'cart-bar-total',
      'cart-view', 'cart-back-btn', 'cart-clear-btn', 'cart-table-display', 'cart-table-select',
      'cart-items-subtitle', 'cart-items-list', 'order-note-input',
      'summary-subtotal', 'summary-gst-row', 'summary-gst', 'summary-total', 'generate-qr-btn',
      'qr-view', 'qr-back-btn', 'qr-order-ref', 'qr-table-badge', 'qr-item-count-badge',
      'qr-svg-container', 'qr-total-amount', 'qr-items-summary', 'qr-order-note-box',
      'copy-order-code-btn', 'new-order-btn',
      'customize-modal', 'custom-diet-badge', 'custom-dish-name', 'custom-dish-desc',
      'custom-close-btn', 'custom-variants-section', 'custom-variants-list',
      'custom-addons-section', 'custom-addons-list', 'custom-note-input',
      'custom-qty-minus', 'custom-qty-val', 'custom-qty-plus', 'custom-add-btn', 'custom-total-price',
      'table-modal', 'table-modal-close', 'table-grid', 'toast'
    ].forEach(function (id) {
      els[id] = qs(id);
    });
  }

  // --- Firestore REST Value Unwrapper ---
  function fromFirestoreValue(raw) {
    if (!raw || typeof raw !== 'object') return null;
    if ('nullValue' in raw) return null;
    if ('booleanValue' in raw) return Boolean(raw.booleanValue);
    if ('integerValue' in raw) return parseInt(raw.integerValue, 10) || 0;
    if ('doubleValue' in raw) return Number(raw.doubleValue) || 0;
    if ('stringValue' in raw) return String(raw.stringValue || '');
    if ('arrayValue' in raw) {
      const vals = raw.arrayValue && Array.isArray(raw.arrayValue.values)
        ? raw.arrayValue.values
        : [];
      return vals.map(fromFirestoreValue);
    }
    if ('mapValue' in raw) {
      const fields = raw.mapValue && raw.mapValue.fields ? raw.mapValue.fields : {};
      return fromFirestoreFields(fields);
    }
    return null;
  }

  function fromFirestoreFields(fields) {
    const out = {};
    Object.keys(fields || {}).forEach(function (k) {
      out[k] = fromFirestoreValue(fields[k]);
    });
    return out;
  }

  // --- Helpers ---
  function money(val) {
    const sym = state.restaurant.currencySymbol || '₹';
    const num = Number(val) || 0;
    return sym + (Math.abs(num % 1) < 0.005 ? num.toFixed(0) : num.toFixed(2));
  }

  function moneyExact(val) {
    const sym = state.restaurant.currencySymbol || '₹';
    return sym + (Number(val) || 0).toFixed(2);
  }

  function esc(str) {
    return String(str == null ? '' : str)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;')
      .replace(/'/g, '&#39;');
  }

  let toastTimer = null;
  function showToast(msg) {
    els['toast'].textContent = msg;
    els['toast'].hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () {
      els['toast'].hidden = true;
    }, 2400);
  }

  function parseTableFromUrl() {
    const params = new URLSearchParams(window.location.search);
    const q = (params.get('table') || params.get('t') || params.get('tb') || '').trim();
    if (q) return q.toUpperCase();
    const m = window.location.pathname.match(/\/(?:table|order)\/([^/?#]+)/i);
    if (m && m[1]) return decodeURIComponent(m[1]).trim().toUpperCase();
    return '';
  }

  function initTheme() {
    const saved = localStorage.getItem(STORAGE_THEME_KEY);
    const prefersDark = window.matchMedia && window.matchMedia('(prefers-color-scheme: dark)').matches;
    applyTheme(saved || (prefersDark ? 'dark' : 'light'));
  }

  function applyTheme(theme) {
    const isDark = theme === 'dark';
    document.documentElement.setAttribute('data-theme', isDark ? 'dark' : 'light');
    els['theme-icon-sun'].hidden = !isDark;
    els['theme-icon-moon'].hidden = isDark;
    els['theme-color-meta'].setAttribute('content', isDark ? '#000000' : '#F2F2F7');
    try { localStorage.setItem(STORAGE_THEME_KEY, isDark ? 'dark' : 'light'); } catch (_) {}
  }

  function loadSavedCart() {
    try {
      const raw = localStorage.getItem(STORAGE_CART_KEY);
      if (!raw) return;
      const parsed = JSON.parse(raw);
      if (parsed && Array.isArray(parsed.cart)) {
        state.cart = parsed.cart;
        state.orderNote = typeof parsed.orderNote === 'string' ? parsed.orderNote : '';
        if (!state.selectedTableCode && typeof parsed.tableCode === 'string') {
          state.selectedTableCode = parsed.tableCode;
        }
      }
    } catch (_) {}
  }

  function saveCart() {
    try {
      localStorage.setItem(
        STORAGE_CART_KEY,
        JSON.stringify({
          cart: state.cart,
          orderNote: state.orderNote,
          tableCode: state.selectedTableCode
        })
      );
    } catch (_) {}
  }

  // --- Fetch Live Menu ---
  async function fetchLiveMenu(manualRefresh) {
    if (!state.items.length) {
      els['loading-state'].hidden = false;
    }
    els['empty-state'].hidden = true;
    els['status-banner'].hidden = true;

    try {
      const res = await fetch(FIRESTORE_LIVE_MENU_URL, {
        method: 'GET',
        cache: 'no-store'
      });

      if (res.status === 404) {
        els['loading-state'].hidden = true;
        showEmptyState(
          'Menu Being Prepared',
          'This restaurant has not pushed its live menu yet. Please ask your waiter or tap Refresh in a moment.',
          'Refresh Menu',
          function () { fetchLiveMenu(true); }
        );
        return;
      }

      if (!res.ok) {
        throw new Error('HTTP ' + res.status);
      }

      const doc = await res.json();
      if (!doc || !doc.fields) {
        throw new Error('Invalid menu document');
      }

      const data = fromFirestoreFields(doc.fields);
      applyMenuPayload(data);
      try {
        localStorage.setItem(STORAGE_MENU_CACHE, JSON.stringify(data));
      } catch (_) {}

      if (manualRefresh) {
        showToast('Menu refreshed (v' + (state.menuVersion || 1) + ')');
      }
    } catch (err) {
      const cached = loadCachedMenu();
      if (cached) {
        applyMenuPayload(cached);
        els['status-banner'].textContent = 'Showing cached menu (offline). Tap refresh once connected.';
        els['status-banner'].hidden = false;
      } else {
        els['loading-state'].hidden = true;
        showEmptyState(
          'Unable to Load Live Menu',
          'Check your mobile internet connection and tap Retry.',
          'Retry',
          function () { fetchLiveMenu(true); }
        );
      }
    }
  }

  function loadCachedMenu() {
    try {
      const raw = localStorage.getItem(STORAGE_MENU_CACHE);
      return raw ? JSON.parse(raw) : null;
    } catch (_) {
      return null;
    }
  }

  function applyMenuPayload(data) {
    els['loading-state'].hidden = true;
    if (data.restaurant && typeof data.restaurant === 'object') {
      state.restaurant = Object.assign({}, state.restaurant, data.restaurant);
    }
    state.categories = Array.isArray(data.categories) ? data.categories : [];
    state.items = Array.isArray(data.items) ? data.items : [];
    state.tables = Array.isArray(data.tables) ? data.tables : [];
    state.hideUnavailable = Boolean(data.hideUnavailable);
    state.menuVersion = Number(data.menuVersion) || 0;
    state.pushedAt = data.pushedAt || null;

    // Reconcile cart items against updated menu prices/availability
    reconcileCartWithLiveMenu();

    document.title = (state.restaurant.name || 'Dawatos') + ' · Live Menu';
    els['restaurant-name'].textContent = state.restaurant.name || 'Dawatos Menu';
    const metaText = (state.restaurant.tagline || '').trim()
      || (state.restaurant.address || '').trim()
      || 'Live Digital Menu · Powered by Dawatos';
    els['restaurant-meta'].textContent = metaText;

    // Render custom Restaurant Profile logo when uploaded in Dawatos
    const logoB64 = (state.restaurant.logoBase64 || '').trim();
    if (logoB64) {
      const prefix = logoB64.startsWith('data:')
        ? logoB64
        : (logoB64.startsWith('/9j/') ? 'data:image/jpeg;base64,' + logoB64 : 'data:image/png;base64,' + logoB64);
      els['restaurant-logo-img'].src = prefix;
      els['restaurant-logo-img'].hidden = false;
      els['brand-default-icon'].hidden = true;
      els['brand-mark'].classList.add('has-logo');
    } else {
      els['restaurant-logo-img'].hidden = true;
      els['brand-default-icon'].hidden = false;
      els['brand-mark'].classList.remove('has-logo');
    }

    // Contact / GST footer strip from Restaurant Profile
    const contactParts = [];
    if (state.restaurant.phone) contactParts.push(state.restaurant.phone);
    if (state.restaurant.address) contactParts.push(state.restaurant.address);
    if (state.restaurant.gstin) contactParts.push('GSTIN: ' + state.restaurant.gstin);
    if (contactParts.length) {
      els['restaurant-contact-footer'].textContent = contactParts.join(' · ');
      els['restaurant-contact-footer'].hidden = false;
    } else {
      els['restaurant-contact-footer'].hidden = true;
    }

    const pushedStr = state.pushedAt ? formatTimestamp(state.pushedAt) : '';
    els['menu-version-label'].textContent =
      'Powered by Dawatos · Live Menu' +
      (state.menuVersion > 0 ? ' v' + state.menuVersion : '') +
      (pushedStr ? ' · Updated ' + pushedStr : '');

    updateTableSelectors();
    checkPreBookedTableState();
    renderCategoryTabs();
    renderMenu();
    updateCartBar();
  }

  function reconcileCartWithLiveMenu() {
    if (!state.items.length || !state.cart.length) return;
    const byId = {};
    state.items.forEach(function (i) { byId[i.id] = i; });
    let removedUnavailable = 0;

    state.cart = state.cart.filter(function (line) {
      const live = byId[line.itemId];
      if (!live || live.isAvailable === false) {
        removedUnavailable++;
        return false;
      }
      // Refresh price in case admin updated prices
      let base = Number(live.price) || 0;
      if (line.variantName && Array.isArray(live.variants)) {
        const v = live.variants.find(function (x) { return x.name === line.variantName; });
        if (v) base = Number(v.price) || base;
      }
      let addOnTotal = 0;
      if (Array.isArray(line.addOns) && Array.isArray(live.addOns)) {
        line.addOns = line.addOns.map(function (a) {
          const liveA = live.addOns.find(function (x) { return x.name === a.name; });
          const p = liveA ? (Number(liveA.price) || 0) : (Number(a.price) || 0);
          addOnTotal += p;
          return { name: a.name, price: p };
        });
      }
      line.name = live.name;
      line.unitPrice = base + addOnTotal;
      line.gstPercent = Number(live.gstPercent != null ? live.gstPercent : state.restaurant.defaultGstPercent) || 0;
      return true;
    });

    if (removedUnavailable > 0) {
      saveCart();
      showToast(removedUnavailable + ' sold-out item(s) removed from cart');
    }
  }

  function formatTimestamp(iso) {
    try {
      const d = new Date(iso);
      if (isNaN(d.getTime())) return '';
      return d.toLocaleTimeString([], { hour: '2-digit', minute: '2-digit' });
    } catch (_) {
      return '';
    }
  }

  function isTablePreBooked(t) {
    if (!t) return false;
    return Boolean(t.isPreBooked) || String(t.status || '').toLowerCase() === 'prebooked';
  }

  function findSelectedTableObj() {
    const code = (state.selectedTableCode || '').trim().toUpperCase();
    if (!code) return null;
    return state.tables.find(function (t) {
      return String(t.code || '').toUpperCase() === code || String(t.id || '').toUpperCase() === code;
    }) || null;
  }

  function checkPreBookedTableState() {
    const matched = findSelectedTableObj();
    const booked = isTablePreBooked(matched);

    if (!booked) {
      els['prebooked-overlay'].hidden = true;
      els['prebooked-inline-banner'].hidden = true;
      els['table-pill-btn'].classList.remove('is-prebooked');
      return;
    }

    els['table-pill-btn'].classList.add('is-prebooked');
    els['table-pill-label'].textContent = 'Table ' + matched.code + ' · Booked';
    els['prebooked-title'].textContent = 'Table ' + matched.code + ' Is Already Booked';
    els['prebooked-desc'].textContent =
      'Table ' + matched.code + (matched.zone ? ' (' + matched.zone + ')' : '') +
      ' is currently marked as Pre-Booked by the restaurant staff. Please ask a waiter to seat you at an available table.';

    const detailBits = [];
    if (matched.preBookedTime) detailBits.push('Reserved for ' + matched.preBookedTime);
    if (matched.preBookedNote) detailBits.push(matched.preBookedNote);
    if (detailBits.length) {
      els['prebooked-details'].textContent = detailBits.join(' · ');
      els['prebooked-details'].hidden = false;
    } else {
      els['prebooked-details'].hidden = true;
    }

    // List free/available tables so guest can switch easily if seated elsewhere
    const availableTables = state.tables.filter(function (t) {
      return !isTablePreBooked(t) && String(t.status || 'free').toLowerCase() === 'free';
    });
    if (availableTables.length) {
      els['prebooked-available-list'].innerHTML = availableTables
        .slice(0, 12)
        .map(function (t) {
          return (
            '<button type="button" class="avail-table-chip" data-switch-table="' + esc(t.code) + '">' +
            esc(t.code) + (t.zone ? ' · ' + esc(t.zone) : '') +
            '</button>'
          );
        })
        .join('');
      els['prebooked-available-wrap'].hidden = false;
    } else {
      els['prebooked-available-wrap'].hidden = true;
    }

    els['prebooked-inline-title'].textContent = 'Table ' + matched.code + ' is Already Pre-Booked';
    els['prebooked-inline-sub'].textContent =
      'Please ask a waiter for an available table before generating your Order QR.';

    const dismissed =
      state.dismissedPreBookedForCode.toUpperCase() === String(matched.code).toUpperCase();
    els['prebooked-overlay'].hidden = dismissed;
    els['prebooked-inline-banner'].hidden = !dismissed;
  }

  // --- Table Selection ---
  function updateTableSelectors() {
    const code = state.selectedTableCode;
    const matched = findSelectedTableObj();
    const booked = isTablePreBooked(matched);

    if (code) {
      els['table-pill-label'].textContent = booked
        ? 'Table ' + code + ' · Booked'
        : 'Table ' + code;
      els['table-pill-btn'].classList.add('has-table');
      els['table-pill-btn'].classList.toggle('is-prebooked', booked);
      els['cart-table-display'].textContent = matched
        ? 'Table ' + matched.code + (matched.zone ? ' · ' + matched.zone : '') + (booked ? ' (Already Booked)' : '')
        : 'Table ' + code;
    } else {
      els['table-pill-label'].textContent = 'Select Table';
      els['table-pill-btn'].classList.remove('has-table');
      els['table-pill-btn'].classList.remove('is-prebooked');
      els['cart-table-display'].textContent = 'Not selected (optional)';
    }

    // Populate dropdown in cart
    const sel = els['cart-table-select'];
    sel.innerHTML = '<option value="">Choose Table…</option>';
    state.tables.forEach(function (t) {
      const tBooked = isTablePreBooked(t);
      const opt = document.createElement('option');
      opt.value = t.code;
      opt.textContent = t.code + (t.zone ? ' (' + t.zone + ')' : '') + (tBooked ? ' — Already Booked' : '');
      if (tBooked) opt.disabled = true;
      if (String(t.code).toUpperCase() === code.toUpperCase()) opt.selected = true;
      sel.appendChild(opt);
    });
    if (code && !matched) {
      const opt = document.createElement('option');
      opt.value = code;
      opt.textContent = 'Table ' + code;
      opt.selected = true;
      sel.appendChild(opt);
    }

    // Populate table modal grid
    const grid = els['table-grid'];
    if (!state.tables.length) {
      grid.innerHTML = '<p class="panel-muted">No tables configured yet. Your waiter can select your table when scanning your Order QR.</p>';
      return;
    }
    grid.innerHTML = state.tables
      .map(function (t) {
        const active = String(t.code).toUpperCase() === code.toUpperCase();
        const tBooked = isTablePreBooked(t);
        return (
          '<button type="button" class="table-choice-btn ' + (active ? 'selected' : '') + (tBooked ? ' is-prebooked' : '') + '" data-table-code="' + esc(t.code) + '">' +
          '<span class="table-choice-code">' + esc(t.code) + '</span>' +
          '<span class="table-choice-sub">' + esc(t.zone || t.name || '') + '</span>' +
          (tBooked ? '<span class="table-choice-booked-tag">Already Booked</span>' : '') +
          '</button>'
        );
      })
      .join('');
  }

  function setSelectedTable(code) {
    state.selectedTableCode = String(code || '').trim().toUpperCase();
    state.dismissedPreBookedForCode = '';
    saveCart();
    updateTableSelectors();
    checkPreBookedTableState();
  }

  // --- Menu Filtering & Rendering ---
  function getFilteredItems() {
    const q = state.searchQuery.trim().toLowerCase();
    const catNameById = {};
    state.categories.forEach(function (c) { catNameById[c.id] = (c.name || '').toLowerCase(); });

    return state.items.filter(function (item) {
      if (state.hideUnavailable && item.isAvailable === false) return false;
      if (state.selectedCategoryId !== 'all' && item.categoryId !== state.selectedCategoryId) {
        return false;
      }
      if (state.dietFilter === 'bestseller' && !item.isBestSeller) return false;
      if (
        (state.dietFilter === 'veg' || state.dietFilter === 'nonVeg' || state.dietFilter === 'egg') &&
        item.dietaryType !== state.dietFilter
      ) {
        return false;
      }
      if (q) {
        const hay = [
          item.name || '',
          item.description || '',
          item.sku || '',
          catNameById[item.categoryId] || ''
        ].join(' ').toLowerCase();
        if (hay.indexOf(q) === -1) return false;
      }
      return true;
    });
  }

  function renderCategoryTabs() {
    const container = els['category-tabs'];
    const activeCats = state.categories.filter(function (c) {
      return state.items.some(function (i) {
        return i.categoryId === c.id && (!state.hideUnavailable || i.isAvailable !== false);
      });
    });

    const buttons = [
      '<button type="button" class="cat-tab ' + (state.selectedCategoryId === 'all' ? 'active' : '') + '" data-cat="all">All (' +
      state.items.filter(function (i) { return !state.hideUnavailable || i.isAvailable !== false; }).length +
      ')</button>'
    ];

    activeCats.forEach(function (c) {
      const count = state.items.filter(function (i) {
        return i.categoryId === c.id && (!state.hideUnavailable || i.isAvailable !== false);
      }).length;
      buttons.push(
        '<button type="button" class="cat-tab ' +
        (state.selectedCategoryId === c.id ? 'active' : '') +
        '" data-cat="' + esc(c.id) + '">' +
        esc(c.name) + ' (' + count + ')</button>'
      );
    });

    container.innerHTML = buttons.join('');
  }

  function totalQtyForItem(itemId) {
    return state.cart.reduce(function (sum, line) {
      return line.itemId === itemId ? sum + line.qty : sum;
    }, 0);
  }

  function hasOptions(item) {
    return (Array.isArray(item.variants) && item.variants.length > 0) ||
      (Array.isArray(item.addOns) && item.addOns.length > 0);
  }

  function displayPriceForItem(item) {
    if (Array.isArray(item.variants) && item.variants.length > 0) {
      const minV = item.variants.reduce(function (min, v) {
        const p = Number(v.price) || 0;
        return p < min ? p : min;
      }, Number(item.variants[0].price) || Number(item.price) || 0);
      return 'From ' + money(minV);
    }
    return money(item.price);
  }

  function renderMenu() {
    const filtered = getFilteredItems();
    const container = els['menu-sections'];

    if (!filtered.length) {
      container.innerHTML = '';
      showEmptyState(
        state.items.length ? 'No matching dishes' : 'No menu items available',
        state.items.length
          ? 'Try clearing your search or selecting another category.'
          : 'The restaurant menu is currently empty.',
        state.items.length ? 'Reset Filters' : 'Refresh',
        function () {
          if (state.items.length) {
            state.searchQuery = '';
            state.dietFilter = 'all';
            state.selectedCategoryId = 'all';
            els['search-input'].value = '';
            els['search-clear-btn'].hidden = true;
            syncDietFilterButtons();
            renderCategoryTabs();
            renderMenu();
          } else {
            fetchLiveMenu(true);
          }
        }
      );
      return;
    }

    els['empty-state'].hidden = true;

    // Group by category order
    const catMap = {};
    state.categories.forEach(function (c, idx) {
      catMap[c.id] = { name: c.name, order: c.sortOrder != null ? c.sortOrder : idx, items: [] };
    });
    const uncategorized = { name: 'Menu', order: 9999, items: [] };

    filtered.forEach(function (item) {
      if (catMap[item.categoryId]) {
        catMap[item.categoryId].items.push(item);
      } else {
        uncategorized.items.push(item);
      }
    });

    const groups = Object.keys(catMap)
      .map(function (k) { return catMap[k]; })
      .concat([uncategorized])
      .filter(function (g) { return g.items.length > 0; })
      .sort(function (a, b) { return a.order - b.order; });

    container.innerHTML = groups
      .map(function (group) {
        const cardsHtml = group.items.map(renderDishCard).join('');
        return (
          '<section class="category-block">' +
          '<div class="category-block-header">' +
          '<h2 class="category-title">' + esc(group.name) + '</h2>' +
          '<span class="category-count">' + group.items.length + ' dish' + (group.items.length === 1 ? '' : 'es') + '</span>' +
          '</div>' +
          '<div class="items-grid">' + cardsHtml + '</div>' +
          '</section>'
        );
      })
      .join('');
  }

  function renderDishCard(item) {
    const available = item.isAvailable !== false;
    const customizable = hasOptions(item);
    const qty = totalQtyForItem(item.id);
    const diet = item.dietaryType || 'veg';

    let actionHtml;
    if (!available) {
      actionHtml = '<button type="button" class="add-btn" disabled>Sold Out</button>';
    } else if (qty > 0 && !customizable) {
      actionHtml =
        '<div class="stepper">' +
        '<button type="button" data-action="quick-dec" data-item-id="' + esc(item.id) + '" aria-label="Decrease">−</button>' +
        '<span>' + qty + '</span>' +
        '<button type="button" data-action="quick-inc" data-item-id="' + esc(item.id) + '" aria-label="Increase">+</button>' +
        '</div>';
    } else {
      const label = qty > 0 ? '+ Add (' + qty + ')' : (customizable ? '+ Customize' : '+ Add');
      actionHtml =
        '<button type="button" class="add-btn" data-action="add-item" data-item-id="' + esc(item.id) + '">' +
        label +
        '</button>';
    }

    return (
      '<article class="dish-card ' + (available ? '' : 'unavailable') + '">' +
      '<div class="dish-top">' +
      '<div>' +
      '<div class="dish-badges">' +
      '<span class="diet-square ' + esc(diet) + '" title="' + esc(diet) + '"></span>' +
      (item.isBestSeller ? '<span class="badge-bestseller">★ Bestseller</span>' : '') +
      (!available ? '<span class="badge-soldout">Sold Out</span>' : '') +
      (item.prepTimeMinutes ? '<span class="badge-prep">~' + esc(item.prepTimeMinutes) + ' min</span>' : '') +
      '</div>' +
      '<h3 class="dish-name">' + esc(item.name) + '</h3>' +
      (item.description ? '<p class="dish-desc">' + esc(item.description) + '</p>' : '') +
      '</div>' +
      '</div>' +
      '<div class="dish-bottom">' +
      '<div class="dish-price-block">' +
      '<span class="dish-price">' + esc(displayPriceForItem(item)) + '</span>' +
      (customizable && available ? '<span class="dish-custom-hint">Customizable</span>' : '') +
      '</div>' +
      actionHtml +
      '</div>' +
      '</article>'
    );
  }

  function showEmptyState(title, msg, btnText, onAction) {
    els['empty-title'].textContent = title;
    els['empty-message'].textContent = msg;
    els['empty-action-btn'].textContent = btnText;
    els['empty-action-btn'].onclick = onAction;
    els['empty-state'].hidden = false;
  }

  // --- Cart Logic ---
  function makeCartKey(itemId, variantName, addOns, note) {
    const addOnIds = (addOns || [])
      .map(function (a) { return a.name; })
      .sort()
      .join('|');
    return [itemId, variantName || '', addOnIds, (note || '').trim().toLowerCase()].join('::');
  }

  function addItemToCart(item, opts) {
    opts = opts || {};
    const variantName = opts.variantName || null;
    const addOns = Array.isArray(opts.addOns) ? opts.addOns : [];
    const note = (opts.note || '').trim();
    const qty = Math.max(1, Number(opts.qty) || 1);

    let basePrice = Number(item.price) || 0;
    if (variantName && Array.isArray(item.variants)) {
      const v = item.variants.find(function (x) { return x.name === variantName; });
      if (v) basePrice = Number(v.price) || basePrice;
    }
    const addOnSum = addOns.reduce(function (s, a) { return s + (Number(a.price) || 0); }, 0);
    const unitPrice = basePrice + addOnSum;
    const key = makeCartKey(item.id, variantName, addOns, note);

    const existing = state.cart.find(function (l) { return l.key === key; });
    if (existing) {
      existing.qty += qty;
    } else {
      state.cart.push({
        key: key,
        itemId: item.id,
        name: item.name,
        dietaryType: item.dietaryType || 'veg',
        variantName: variantName,
        addOns: addOns,
        unitPrice: unitPrice,
        gstPercent: Number(item.gstPercent != null ? item.gstPercent : state.restaurant.defaultGstPercent) || 0,
        qty: qty,
        note: note
      });
    }

    saveCart();
    renderMenu();
    updateCartBar();
  }

  function adjustCartLine(key, delta) {
    const idx = state.cart.findIndex(function (l) { return l.key === key; });
    if (idx === -1) return;
    state.cart[idx].qty += delta;
    if (state.cart[idx].qty <= 0) {
      state.cart.splice(idx, 1);
    }
    saveCart();
    renderMenu();
    updateCartBar();
    if (!els['cart-view'].hidden) {
      if (!state.cart.length) {
        closeCartView();
        showToast('Cart cleared');
      } else {
        renderCartView();
      }
    }
  }

  function quickAdjustSimpleItem(itemId, delta) {
    const line = state.cart.find(function (l) { return l.itemId === itemId; });
    if (line) {
      adjustCartLine(line.key, delta);
    } else if (delta > 0) {
      const item = state.items.find(function (i) { return i.id === itemId; });
      if (item) addItemToCart(item);
    }
  }

  function computeCartTotals() {
    let itemCount = 0;
    let subtotal = 0;
    let gstTotal = 0;
    const gstEnabled = state.restaurant.gstEnabledByDefault !== false;

    state.cart.forEach(function (line) {
      const lineSub = line.unitPrice * line.qty;
      itemCount += line.qty;
      subtotal += lineSub;
      if (gstEnabled) {
        gstTotal += lineSub * ((Number(line.gstPercent) || 0) / 100);
      }
    });

    return {
      itemCount: itemCount,
      subtotal: subtotal,
      gstTotal: gstTotal,
      grandTotal: subtotal + gstTotal,
      gstEnabled: gstEnabled
    };
  }

  function updateCartBar() {
    const totals = computeCartTotals();
    if (totals.itemCount === 0) {
      els['floating-cart-bar'].hidden = true;
      return;
    }
    els['cart-bar-count'].textContent = totals.itemCount + ' item' + (totals.itemCount === 1 ? '' : 's');
    els['cart-bar-total'].textContent = money(totals.grandTotal);
    els['floating-cart-bar'].hidden = false;
  }

  // --- Customization Modal ---
  function openCustomizeModal(item) {
    state.customizingItem = item;
    state.customVariantName = (Array.isArray(item.variants) && item.variants.length > 0)
      ? item.variants[0].name
      : null;
    state.customAddOnNames = new Set();
    state.customQty = 1;

    els['custom-diet-badge'].className = 'diet-square ' + (item.dietaryType || 'veg');
    els['custom-dish-name'].textContent = item.name;
    els['custom-dish-desc'].textContent = item.description || '';
    els['custom-note-input'].value = '';

    renderCustomizeOptions();
    els['customize-modal'].hidden = false;
  }

  function renderCustomizeOptions() {
    const item = state.customizingItem;
    if (!item) return;

    const variants = Array.isArray(item.variants) ? item.variants : [];
    els['custom-variants-section'].hidden = variants.length === 0;
    if (variants.length) {
      els['custom-variants-list'].innerHTML = variants
        .map(function (v) {
          const sel = v.name === state.customVariantName;
          return (
            '<div class="option-row ' + (sel ? 'selected' : '') + '" data-variant="' + esc(v.name) + '">' +
            '<div class="option-left">' +
            '<input type="radio" name="pg_variant" ' + (sel ? 'checked' : '') + ' tabindex="-1" />' +
            '<span>' + esc(v.name) + '</span>' +
            '</div>' +
            '<span class="option-price">' + esc(money(v.price)) + '</span>' +
            '</div>'
          );
        })
        .join('');
    }

    const addOns = Array.isArray(item.addOns) ? item.addOns : [];
    els['custom-addons-section'].hidden = addOns.length === 0;
    if (addOns.length) {
      els['custom-addons-list'].innerHTML = addOns
        .map(function (a) {
          const sel = state.customAddOnNames.has(a.name);
          return (
            '<div class="option-row ' + (sel ? 'selected' : '') + '" data-addon="' + esc(a.name) + '">' +
            '<div class="option-left">' +
            '<input type="checkbox" ' + (sel ? 'checked' : '') + ' tabindex="-1" />' +
            '<span>' + esc(a.name) + '</span>' +
            '</div>' +
            '<span class="option-price">+' + esc(money(a.price)) + '</span>' +
            '</div>'
          );
        })
        .join('');
    }

    els['custom-qty-val'].textContent = String(state.customQty);
    let base = Number(item.price) || 0;
    if (state.customVariantName) {
      const mv = variants.find(function (v) { return v.name === state.customVariantName; });
      if (mv) base = Number(mv.price) || base;
    }
    let extra = 0;
    addOns.forEach(function (a) {
      if (state.customAddOnNames.has(a.name)) extra += Number(a.price) || 0;
    });
    els['custom-total-price'].textContent = money((base + extra) * state.customQty);
  }

  function closeCustomizeModal() {
    els['customize-modal'].hidden = true;
    state.customizingItem = null;
  }

  // --- Cart View ---
  function openCartView() {
    if (!state.cart.length) {
      showToast('Select at least one dish first');
      return;
    }
    els['order-note-input'].value = state.orderNote;
    renderCartView();
    els['cart-view'].hidden = false;
  }

  function closeCartView() {
    els['cart-view'].hidden = true;
  }

  function renderCartView() {
    const totals = computeCartTotals();
    els['cart-items-subtitle'].textContent =
      totals.itemCount + ' item' + (totals.itemCount === 1 ? '' : 's');

    els['cart-items-list'].innerHTML = state.cart
      .map(function (line) {
        const metaParts = [];
        if (line.variantName) metaParts.push(line.variantName);
        if (line.addOns && line.addOns.length) {
          metaParts.push('+ ' + line.addOns.map(function (a) { return a.name; }).join(', '));
        }
        return (
          '<div class="cart-item-row">' +
          '<div class="cart-item-info">' +
          '<div class="cart-item-title-line">' +
          '<span class="diet-square ' + esc(line.dietaryType || 'veg') + '"></span>' +
          '<span class="cart-item-name">' + esc(line.name) + '</span>' +
          '</div>' +
          (metaParts.length ? '<div class="cart-item-meta">' + esc(metaParts.join(' · ')) + '</div>' : '') +
          '<div class="cart-item-meta">' + esc(money(line.unitPrice)) + ' each</div>' +
          (line.note ? '<div class="cart-item-note">Note: ' + esc(line.note) + '</div>' : '') +
          '</div>' +
          '<div class="cart-item-controls">' +
          '<div class="stepper">' +
          '<button type="button" data-cart-dec="' + esc(line.key) + '" aria-label="Decrease">−</button>' +
          '<span>' + line.qty + '</span>' +
          '<button type="button" data-cart-inc="' + esc(line.key) + '" aria-label="Increase">+</button>' +
          '</div>' +
          '<span class="cart-item-line-total">' + esc(moneyExact(line.unitPrice * line.qty)) + '</span>' +
          '</div>' +
          '</div>'
        );
      })
      .join('');

    els['summary-subtotal'].textContent = moneyExact(totals.subtotal);
    els['summary-gst-row'].hidden = !totals.gstEnabled;
    els['summary-gst'].textContent = moneyExact(totals.gstTotal);
    els['summary-total'].textContent = moneyExact(totals.grandTotal);
  }

  // --- Self-Contained Order QR Generation (PGO v2) ---
  function generateOrderRef() {
    const n = Math.floor(1000 + Math.random() * 9000);
    return 'ORD-' + n;
  }

  function buildOrderQrPayload(orderRef, includeFallbackMeta) {
    const items = state.cart.map(function (line) {
      const addOnNames = (line.addOns || []).map(function (a) { return a.name; });
      const row = [
        line.itemId,
        line.qty,
        line.variantName || '',
        addOnNames,
        line.note || ''
      ];
      if (includeFallbackMeta) {
        row.push(line.name);
        row.push(Math.round(line.unitPrice * 100) / 100);
      } else {
        // Trim trailing empty fields for minimum QR size on huge orders
        while (row.length > 2) {
          const last = row[row.length - 1];
          const isEmpty = last === '' || (Array.isArray(last) && last.length === 0);
          if (isEmpty) row.pop();
          else break;
        }
      }
      return row;
    });

    const payload = {
      t: 'PGO',
      v: 2,
      id: orderRef,
      i: items
    };
    if (state.selectedTableCode) payload.tb = state.selectedTableCode;
    if (state.orderNote.trim()) payload.n = state.orderNote.trim();
    return JSON.stringify(payload);
  }

  function openQrView() {
    if (!state.cart.length) {
      showToast('Your cart is empty');
      return;
    }
    const curTable = findSelectedTableObj();
    if (isTablePreBooked(curTable)) {
      showToast('Table ' + curTable.code + ' is already pre-booked. Please select an available table.');
      state.dismissedPreBookedForCode = '';
      checkPreBookedTableState();
      return;
    }

    state.orderNote = els['order-note-input'].value.trim();
    saveCart();

    const ref = generateOrderRef();
    let payloadStr = buildOrderQrPayload(ref, true);
    if (payloadStr.length > 680) {
      payloadStr = buildOrderQrPayload(ref, false);
    }

    try {
      const svg = window.PlateGridQR.renderSvg(payloadStr, 4);
      state.activeOrderRef = ref;
      state.activeQrPayload = payloadStr;

      const totals = computeCartTotals();
      els['qr-order-ref'].textContent = ref;
      els['qr-table-badge'].textContent = state.selectedTableCode
        ? 'Table ' + state.selectedTableCode
        : 'Walk-In / Select at Table';
      els['qr-item-count-badge'].textContent =
        totals.itemCount + ' item' + (totals.itemCount === 1 ? '' : 's');
      els['qr-svg-container'].innerHTML = svg;
      els['qr-total-amount'].textContent = moneyExact(totals.grandTotal);

      els['qr-items-summary'].innerHTML = state.cart
        .map(function (line) {
          const extras = [];
          if (line.variantName) extras.push(line.variantName);
          if (line.addOns && line.addOns.length) {
            extras.push('+ ' + line.addOns.map(function (a) { return a.name; }).join(', '));
          }
          if (line.note) extras.push('Note: ' + line.note);
          return (
            '<div class="qr-summary-line">' +
            '<div>' +
            '<span class="qr-summary-qty">' + line.qty + '×</span>' +
            '<strong>' + esc(line.name) + '</strong>' +
            (extras.length ? '<div class="cart-item-meta">' + esc(extras.join(' · ')) + '</div>' : '') +
            '</div>' +
            '<strong>' + esc(moneyExact(line.unitPrice * line.qty)) + '</strong>' +
            '</div>'
          );
        })
        .join('');

      if (state.orderNote) {
        els['qr-order-note-box'].textContent = 'Kitchen Note: ' + state.orderNote;
        els['qr-order-note-box'].hidden = false;
      } else {
        els['qr-order-note-box'].hidden = true;
      }

      els['qr-view'].hidden = false;
    } catch (e) {
      showToast('Could not generate Order QR. Please split very large orders.');
    }
  }

  function syncDietFilterButtons() {
    document.querySelectorAll('.filter-chip').forEach(function (btn) {
      btn.classList.toggle('active', btn.getAttribute('data-diet') === state.dietFilter);
    });
  }

  // --- Event Binding ---
  function bindEvents() {
    els['theme-btn'].addEventListener('click', function () {
      const cur = document.documentElement.getAttribute('data-theme');
      applyTheme(cur === 'dark' ? 'light' : 'dark');
    });

    els['refresh-btn'].addEventListener('click', function () {
      fetchLiveMenu(true);
    });

    els['table-pill-btn'].addEventListener('click', function () {
      els['table-modal'].hidden = false;
    });

    els['table-modal-close'].addEventListener('click', function () {
      els['table-modal'].hidden = true;
    });

    els['table-modal'].addEventListener('click', function (e) {
      if (e.target === els['table-modal']) els['table-modal'].hidden = true;
    });

    els['table-grid'].addEventListener('click', function (e) {
      const btn = e.target.closest('[data-table-code]');
      if (!btn) return;
      setSelectedTable(btn.getAttribute('data-table-code'));
      els['table-modal'].hidden = true;
      const chosen = findSelectedTableObj();
      if (isTablePreBooked(chosen)) {
        showToast('Table ' + chosen.code + ' is already pre-booked');
      } else {
        showToast('Selected Table ' + state.selectedTableCode);
      }
    });

    els['prebooked-refresh-btn'].addEventListener('click', function () {
      state.dismissedPreBookedForCode = '';
      fetchLiveMenu(true);
    });

    els['prebooked-browse-btn'].addEventListener('click', function () {
      const matched = findSelectedTableObj();
      state.dismissedPreBookedForCode = matched ? matched.code : state.selectedTableCode;
      checkPreBookedTableState();
    });

    els['prebooked-inline-switch-btn'].addEventListener('click', function () {
      els['table-modal'].hidden = false;
    });

    els['prebooked-available-list'].addEventListener('click', function (e) {
      const chip = e.target.closest('[data-switch-table]');
      if (!chip) return;
      const code = chip.getAttribute('data-switch-table');
      setSelectedTable(code);
      showToast('Switched to available Table ' + code);
    });

    document.addEventListener('visibilitychange', function () {
      if (document.visibilityState === 'visible') {
        fetchLiveMenu(false);
      }
    });

    els['search-input'].addEventListener('input', function () {
      state.searchQuery = els['search-input'].value;
      els['search-clear-btn'].hidden = !state.searchQuery;
      renderMenu();
    });

    els['search-clear-btn'].addEventListener('click', function () {
      state.searchQuery = '';
      els['search-input'].value = '';
      els['search-clear-btn'].hidden = true;
      renderMenu();
    });

    document.querySelector('.diet-row').addEventListener('click', function (e) {
      const btn = e.target.closest('[data-diet]');
      if (!btn) return;
      state.dietFilter = btn.getAttribute('data-diet');
      syncDietFilterButtons();
      renderMenu();
    });

    els['category-tabs'].addEventListener('click', function (e) {
      const btn = e.target.closest('[data-cat]');
      if (!btn) return;
      state.selectedCategoryId = btn.getAttribute('data-cat');
      renderCategoryTabs();
      renderMenu();
    });

    els['menu-sections'].addEventListener('click', function (e) {
      const btn = e.target.closest('[data-action]');
      if (!btn) return;
      const action = btn.getAttribute('data-action');
      const itemId = btn.getAttribute('data-item-id');
      const item = state.items.find(function (i) { return i.id === itemId; });
      if (!item) return;

      if (action === 'add-item') {
        if (hasOptions(item)) {
          openCustomizeModal(item);
        } else {
          addItemToCart(item);
        }
      } else if (action === 'quick-inc') {
        quickAdjustSimpleItem(itemId, 1);
      } else if (action === 'quick-dec') {
        quickAdjustSimpleItem(itemId, -1);
      }
    });

    // Customize modal events
    els['custom-close-btn'].addEventListener('click', closeCustomizeModal);
    els['customize-modal'].addEventListener('click', function (e) {
      if (e.target === els['customize-modal']) closeCustomizeModal();
    });

    els['custom-variants-list'].addEventListener('click', function (e) {
      const row = e.target.closest('[data-variant]');
      if (!row) return;
      state.customVariantName = row.getAttribute('data-variant');
      renderCustomizeOptions();
    });

    els['custom-addons-list'].addEventListener('click', function (e) {
      const row = e.target.closest('[data-addon]');
      if (!row) return;
      const name = row.getAttribute('data-addon');
      if (state.customAddOnNames.has(name)) state.customAddOnNames.delete(name);
      else state.customAddOnNames.add(name);
      renderCustomizeOptions();
    });

    els['custom-qty-minus'].addEventListener('click', function () {
      state.customQty = Math.max(1, state.customQty - 1);
      renderCustomizeOptions();
    });

    els['custom-qty-plus'].addEventListener('click', function () {
      state.customQty = Math.min(30, state.customQty + 1);
      renderCustomizeOptions();
    });

    els['custom-add-btn'].addEventListener('click', function () {
      const item = state.customizingItem;
      if (!item) return;
      const addOns = (item.addOns || []).filter(function (a) {
        return state.customAddOnNames.has(a.name);
      });
      addItemToCart(item, {
        variantName: state.customVariantName,
        addOns: addOns,
        note: els['custom-note-input'].value.trim(),
        qty: state.customQty
      });
      closeCustomizeModal();
      showToast('Added ' + item.name + ' to cart');
    });

    // Cart view events
    els['open-cart-btn'].addEventListener('click', openCartView);
    els['cart-back-btn'].addEventListener('click', closeCartView);
    els['cart-clear-btn'].addEventListener('click', function () {
      state.cart = [];
      state.orderNote = '';
      saveCart();
      renderMenu();
      updateCartBar();
      closeCartView();
      showToast('Cart cleared');
    });

    els['cart-table-select'].addEventListener('change', function () {
      setSelectedTable(els['cart-table-select'].value);
    });

    els['order-note-input'].addEventListener('input', function () {
      state.orderNote = els['order-note-input'].value;
      saveCart();
    });

    els['cart-items-list'].addEventListener('click', function (e) {
      const dec = e.target.closest('[data-cart-dec]');
      if (dec) {
        adjustCartLine(dec.getAttribute('data-cart-dec'), -1);
        return;
      }
      const inc = e.target.closest('[data-cart-inc]');
      if (inc) {
        adjustCartLine(inc.getAttribute('data-cart-inc'), 1);
      }
    });

    els['generate-qr-btn'].addEventListener('click', openQrView);

    // QR view events
    els['qr-back-btn'].addEventListener('click', function () {
      els['qr-view'].hidden = true;
    });

    els['copy-order-code-btn'].addEventListener('click', function () {
      if (!state.activeQrPayload) return;
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(state.activeQrPayload).then(
          function () { showToast('Order code copied — waiter can paste it in POS'); },
          function () { showToast('Unable to copy automatically'); }
        );
      } else {
        showToast('Clipboard not supported on this browser');
      }
    });

    els['new-order-btn'].addEventListener('click', function () {
      state.cart = [];
      state.orderNote = '';
      saveCart();
      els['qr-view'].hidden = true;
      els['cart-view'].hidden = true;
      renderMenu();
      updateCartBar();
      showToast('Ready for a new order');
    });
  }

  // --- Bootstrap ---
  function boot() {
    initElements();
    initTheme();
    const urlTable = parseTableFromUrl();
    loadSavedCart();
    if (urlTable) {
      state.selectedTableCode = urlTable;
    }
    bindEvents();
    updateTableSelectors();
    fetchLiveMenu(false);
  }

  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', boot);
  } else {
    boot();
  }
})();
