(function () {
  'use strict';

  var THEME_KEY = 'dawatos_portal_theme';
  var ADMIN_KEY_SESSION = 'dawatos_platform_admin_key';

  var SUN_SVG =
    '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2"/><path d="M12 20v2"/><path d="m4.93 4.93 1.41 1.41"/><path d="m17.66 17.66 1.41 1.41"/><path d="M2 12h2"/><path d="M20 12h2"/><path d="m6.34 17.66-1.41 1.41"/><path d="m19.07 4.93-1.41 1.41"/></svg>';
  var MOON_SVG =
    '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"/></svg>';

  var APP_CONFIG = {
    apiBaseUrl: 'https://api.dawatos.in'
  };

  var state = {
    adminKey: '',
    restaurants: [],
    filterStatus: 'all',
    searchQuery: '',
    selectedId: null,
    pendingRequests: 0,
    coldTimer: null
  };

  function el(id) {
    return document.getElementById(id);
  }

  function show(node, visible) {
    if (!node) return;
    node.classList.toggle('hidden', !visible);
  }

  function trimTrailingSlash(url) {
    return String(url || '').trim().replace(/\/+$/, '');
  }

  function showToast(message, kind) {
    var root = el('toastRoot');
    if (!root) return;
    var node = document.createElement('div');
    node.className = 'toast' + (kind ? ' ' + kind : '');
    node.textContent = message;
    root.appendChild(node);
    window.setTimeout(function () {
      if (node.parentNode) node.parentNode.removeChild(node);
    }, 4000);
  }

  function initThemeToggle() {
    var btn = el('themeToggleBtn');
    if (!btn) return;
    function syncIcon() {
      var cur = document.documentElement.getAttribute('data-theme') === 'dark' ? 'dark' : 'light';
      btn.innerHTML = cur === 'dark' ? SUN_SVG : MOON_SVG;
    }
    syncIcon();
    btn.addEventListener('click', function () {
      var cur = document.documentElement.getAttribute('data-theme') === 'dark' ? 'dark' : 'light';
      var next = cur === 'dark' ? 'light' : 'dark';
      document.documentElement.setAttribute('data-theme', next);
      try {
        window.localStorage.setItem(THEME_KEY, next);
      } catch (_) {}
      syncIcon();
    });
  }

  function beginRequestUi() {
    state.pendingRequests += 1;
    if (!state.coldTimer) {
      state.coldTimer = window.setTimeout(function () {
        if (state.pendingRequests > 0) {
          show(el('coldStartBanner'), true);
        }
      }, 2200);
    }
  }

  function endRequestUi() {
    state.pendingRequests = Math.max(0, state.pendingRequests - 1);
    if (state.pendingRequests === 0) {
      if (state.coldTimer) {
        window.clearTimeout(state.coldTimer);
        state.coldTimer = null;
      }
      show(el('coldStartBanner'), false);
    }
  }

  async function loadConfig() {
    try {
      var resp = await window.fetch('/config.json', { cache: 'no-store' });
      if (!resp.ok) return;
      var cfg = await resp.json();
      if (cfg && cfg.apiBaseUrl) {
        APP_CONFIG.apiBaseUrl = trimTrailingSlash(cfg.apiBaseUrl);
      }
    } catch (_) {}
  }

  async function adminFetch(path, options) {
    var opts = options || {};
    var headers = {
      'X-Platform-Admin-Key': state.adminKey
    };
    if (opts.json !== undefined) {
      headers['Content-Type'] = 'application/json';
    }

    beginRequestUi();
    try {
      var resp = await window.fetch(APP_CONFIG.apiBaseUrl + path, {
        method: opts.method || 'GET',
        headers: headers,
        body: opts.json !== undefined ? JSON.stringify(opts.json) : undefined
      });
      if (resp.status === 403) {
        clearAdminSession();
      }
      if (!resp.ok) {
        var msg = 'Request failed (' + resp.status + ')';
        try {
          var errData = await resp.json();
          if (typeof errData.detail === 'string') msg = errData.detail;
        } catch (_) {}
        throw new Error(msg);
      }
      return await resp.json();
    } finally {
      endRequestUi();
    }
  }

  function clearAdminSession() {
    state.adminKey = '';
    state.restaurants = [];
    state.selectedId = null;
    try {
      window.sessionStorage.removeItem(ADMIN_KEY_SESSION);
    } catch (_) {}
    show(el('manageModalBackdrop'), false);
    show(el('adminMainShell'), false);
    show(el('lockAdminBtn'), false);
    show(el('adminAuthCard'), true);
  }

  function renderKpis() {
    var total = state.restaurants.length;
    var active = 0;
    var trial = 0;
    var attention = 0;
    state.restaurants.forEach(function (r) {
      var st = String(r.subscription_status || '').toLowerCase();
      var plan = String(r.plan_tier || 'trial').toLowerCase();
      if (st === 'grace' || st === 'suspended') attention += 1;
      else if (st === 'trial' || plan === 'trial') trial += 1;
      else if (st === 'active') active += 1;
    });
    el('kpiTotal').textContent = String(total);
    el('kpiActive').textContent = String(active);
    el('kpiTrial').textContent = String(trial);
    el('kpiAttention').textContent = String(attention);
  }

  function filteredRestaurants() {
    var q = state.searchQuery.trim().toLowerCase();
    return state.restaurants.filter(function (r) {
      var st = String(r.subscription_status || '').toLowerCase();
      if (state.filterStatus !== 'all' && st !== state.filterStatus) {
        return false;
      }
      if (!q) return true;
      var haystack = [
        r.name,
        r.slug,
        r.city,
        r.owner_email,
        r.owner_phone,
        r.phone,
        r.pairing_code,
        r.custom_menu_url
      ]
        .join(' ')
        .toLowerCase();
      return haystack.indexOf(q) !== -1;
    });
  }

  function renderTable() {
    renderKpis();
    var tbody = el('restaurantsTableBody');
    tbody.innerHTML = '';
    var rows = filteredRestaurants();

    if (rows.length === 0) {
      var emptyTr = document.createElement('tr');
      var emptyTd = document.createElement('td');
      emptyTd.colSpan = 9;
      emptyTd.className = 'muted';
      emptyTd.textContent = 'No matching restaurants found.';
      emptyTr.appendChild(emptyTd);
      tbody.appendChild(emptyTr);
      return;
    }

    rows.forEach(function (r) {
      var tr = document.createElement('tr');

      var tdName = document.createElement('td');
      var strong = document.createElement('strong');
      strong.textContent = r.name || 'Restaurant';
      var subDiv = document.createElement('div');
      subDiv.className = 'small muted mono';
      subDiv.textContent = (r.slug || '-') + ' · ' + (r.pairing_code || '-');
      tdName.appendChild(strong);
      tdName.appendChild(subDiv);
      tr.appendChild(tdName);

      var tdCity = document.createElement('td');
      tdCity.textContent = (r.city || '-') + ' (' + (r.state_code || '24') + ')';
      tr.appendChild(tdCity);

      var tdContact = document.createElement('td');
      var emailDiv = document.createElement('div');
      emailDiv.textContent = r.owner_email || '-';
      var phoneDiv = document.createElement('div');
      phoneDiv.className = 'small muted mono';
      phoneDiv.textContent = r.owner_phone || r.phone || '-';
      tdContact.appendChild(emailDiv);
      tdContact.appendChild(phoneDiv);
      tr.appendChild(tdContact);

      var tdStep = document.createElement('td');
      tdStep.className = 'mono small';
      tdStep.textContent = r.onboarding_step || 'registered';
      tr.appendChild(tdStep);

      var tdPlan = document.createElement('td');
      tdPlan.textContent = r.plan_tier || 'trial';
      tr.appendChild(tdPlan);

      var tdStatus = document.createElement('td');
      var badge = document.createElement('span');
      var st = String(r.subscription_status || 'trial').toLowerCase();
      badge.className = 'badge ' + st;
      badge.textContent = st;
      tdStatus.appendChild(badge);
      tr.appendChild(tdStatus);

      var tdExp = document.createElement('td');
      tdExp.className = 'mono small';
      tdExp.textContent = r.subscription_expires_at
        ? String(r.subscription_expires_at).slice(0, 10)
        : '-';
      tr.appendChild(tdExp);

      var tdUrl = document.createElement('td');
      tdUrl.className = 'mono small';
      tdUrl.textContent = r.custom_menu_url || '(platform default)';
      tr.appendChild(tdUrl);

      var tdAct = document.createElement('td');
      var btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'btn btn-secondary btn-sm';
      btn.textContent = 'Manage';
      btn.addEventListener('click', function () {
        openManageModal(r.id);
      });
      tdAct.appendChild(btn);
      tr.appendChild(tdAct);

      tbody.appendChild(tr);
    });
  }

  function defaultOneYearDate() {
    var d = new Date();
    d.setUTCDate(d.getUTCDate() + 365);
    return d.toISOString().slice(0, 10);
  }

  function openManageModal(restId) {
    var rest = null;
    for (var i = 0; i < state.restaurants.length; i++) {
      if (state.restaurants[i].id === restId) {
        rest = state.restaurants[i];
        break;
      }
    }
    if (!rest) return;
    state.selectedId = rest.id;

    el('manageModalTitle').textContent = rest.name || 'Manage Restaurant';
    el('manageModalSub').textContent =
      (rest.slug || '') + ' · ' + (rest.pairing_code || '') + ' · ' + (rest.owner_email || '');
    show(el('manageModalError'), false);

    el('admCustomMenuUrl').value = rest.custom_menu_url || '';
    el('admMenuMode').value = rest.menu_url_mode || 'platform_default';
    el('admOnboardingStep').value = rest.onboarding_step || 'registered';

    el('admPlanCode').value = 'starter_yearly';
    el('admPlanTier').value =
      rest.plan_tier && rest.plan_tier !== 'trial' ? rest.plan_tier : 'starter';
    el('admProvider').value = 'manual_upi';
    el('admAmountInr').value = '5999';
    el('admProviderRef').value = '';
    el('admEndsAt').value = defaultOneYearDate();
    el('admGraceDays').value = '7';
    el('admSubNotes').value = '';

    var st = String(rest.subscription_status || 'active').toLowerCase();
    el('admStatusSelect').value = st === 'trial' ? 'active' : st;
    el('admStatusGraceDays').value = '';
    el('admStatusNotes').value = '';

    show(el('manageModalBackdrop'), true);
  }

  function replaceRestaurantRow(updatedRest) {
    if (!updatedRest || !updatedRest.id) return;
    for (var i = 0; i < state.restaurants.length; i++) {
      if (state.restaurants[i].id === updatedRest.id) {
        state.restaurants[i] = updatedRest;
        break;
      }
    }
    renderTable();
  }

  async function refreshRestaurantsList() {
    var list = await adminFetch('/api/v1/platform/restaurants');
    state.restaurants = Array.isArray(list) ? list : [];
    show(el('adminAuthCard'), false);
    show(el('adminMainShell'), true);
    show(el('lockAdminBtn'), true);
    renderTable();
  }

  function wireEvents() {
    el('adminAuthForm').addEventListener('submit', async function (ev) {
      ev.preventDefault();
      var errBox = el('adminAuthError');
      show(errBox, false);
      var key = el('platformAdminKeyInput').value.trim();
      if (!key) {
        errBox.textContent = 'Enter your X-Platform-Admin-Key.';
        show(errBox, true);
        return;
      }

      state.adminKey = key;
      var btn = el('unlockAdminBtn');
      btn.disabled = true;
      try {
        await refreshRestaurantsList();
        try {
          window.sessionStorage.setItem(ADMIN_KEY_SESSION, key);
        } catch (_) {}
        el('platformAdminKeyInput').value = '';
        showToast('Platform Admin Console unlocked.', 'success');
      } catch (err) {
        errBox.textContent = err.message || 'Invalid platform admin key.';
        show(errBox, true);
      } finally {
        btn.disabled = false;
      }
    });

    el('lockAdminBtn').addEventListener('click', function () {
      clearAdminSession();
      showToast('Admin console locked and session key cleared.', 'success');
    });

    el('adminRefreshBtn').addEventListener('click', async function () {
      try {
        await refreshRestaurantsList();
        showToast('Restaurant list reloaded.', 'success');
      } catch (err) {
        showToast(err.message || 'Failed to reload list.', 'error');
      }
    });

    el('adminSearchInput').addEventListener('input', function () {
      state.searchQuery = el('adminSearchInput').value || '';
      renderTable();
    });

    var filterBtns = el('statusFilterGroup').querySelectorAll('button[data-filter]');
    filterBtns.forEach(function (btn) {
      btn.addEventListener('click', function () {
        state.filterStatus = btn.getAttribute('data-filter') || 'all';
        filterBtns.forEach(function (b) {
          b.classList.toggle('active', b === btn);
        });
        renderTable();
      });
    });

    el('closeManageModalBtn').addEventListener('click', function () {
      show(el('manageModalBackdrop'), false);
    });

    el('admPlanCode').addEventListener('change', function () {
      var pc = el('admPlanCode').value;
      if (pc === 'pro_yearly') {
        el('admPlanTier').value = 'pro';
        el('admAmountInr').value = '9999';
      } else if (pc === 'starter_yearly') {
        el('admPlanTier').value = 'starter';
        el('admAmountInr').value = '5999';
      }
    });

    el('admCustomMenuUrl').addEventListener('input', function () {
      var v = el('admCustomMenuUrl').value.trim();
      el('admMenuMode').value = v ? 'custom_cloudflare' : 'platform_default';
    });

    el('adminMenuUrlForm').addEventListener('submit', async function (ev) {
      ev.preventDefault();
      if (!state.selectedId) return;
      var errBox = el('manageModalError');
      show(errBox, false);
      var btn = el('admSaveMenuBtn');
      btn.disabled = true;
      try {
        var customUrl = el('admCustomMenuUrl').value.trim();
        var mode = el('admMenuMode').value;
        var updated = await adminFetch(
          '/api/v1/platform/restaurants/' + encodeURIComponent(state.selectedId) + '/menu-url',
          {
            method: 'PATCH',
            json: {
              custom_menu_url: customUrl,
              menu_url_mode: customUrl ? mode : 'platform_default',
              onboarding_step: el('admOnboardingStep').value
            }
          }
        );
        replaceRestaurantRow(updated);
        show(el('manageModalBackdrop'), false);
        showToast('Custom menu URL updated for ' + updated.name, 'success');
      } catch (err) {
        errBox.textContent = err.message || 'Failed to update menu URL.';
        show(errBox, true);
      } finally {
        btn.disabled = false;
      }
    });

    el('adminSubForm').addEventListener('submit', async function (ev) {
      ev.preventDefault();
      if (!state.selectedId) return;
      var errBox = el('manageModalError');
      show(errBox, false);
      var btn = el('admActivateSubBtn');
      btn.disabled = true;
      try {
        var endsDate = el('admEndsAt').value;
        var res = await adminFetch(
          '/api/v1/platform/restaurants/' + encodeURIComponent(state.selectedId) + '/subscription',
          {
            method: 'POST',
            json: {
              plan_code: el('admPlanCode').value,
              plan_tier: el('admPlanTier').value,
              payment_provider: el('admProvider').value,
              provider_ref: el('admProviderRef').value.trim(),
              amount_inr: Number(el('admAmountInr').value || 0),
              ends_at: endsDate + 'T23:59:59Z',
              grace_days: Number(el('admGraceDays').value || 7),
              notes: el('admSubNotes').value.trim()
            }
          }
        );
        replaceRestaurantRow(res.restaurant || res);
        show(el('manageModalBackdrop'), false);
        showToast('Subscription activated cleanly.', 'success');
      } catch (err) {
        errBox.textContent = err.message || 'Failed to activate subscription.';
        show(errBox, true);
      } finally {
        btn.disabled = false;
      }
    });

    el('adminStatusForm').addEventListener('submit', async function (ev) {
      ev.preventDefault();
      if (!state.selectedId) return;
      var errBox = el('manageModalError');
      show(errBox, false);
      var btn = el('admSaveStatusBtn');
      btn.disabled = true;
      try {
        var gd = el('admStatusGraceDays').value.trim();
        var body = {
          status: el('admStatusSelect').value,
          notes: el('admStatusNotes').value.trim()
        };
        if (gd !== '') {
          body.grace_days = Number(gd);
        }
        var updated = await adminFetch(
          '/api/v1/platform/restaurants/' + encodeURIComponent(state.selectedId) + '/status',
          {
            method: 'PATCH',
            json: body
          }
        );
        replaceRestaurantRow(updated);
        show(el('manageModalBackdrop'), false);
        showToast('Account status updated to ' + updated.subscription_status, 'success');
      } catch (err) {
        errBox.textContent = err.message || 'Failed to update status.';
        show(errBox, true);
      } finally {
        btn.disabled = false;
      }
    });
  }

  async function boot() {
    initThemeToggle();
    wireEvents();
    await loadConfig();

    try {
      var savedKey = window.sessionStorage.getItem(ADMIN_KEY_SESSION) || '';
      if (savedKey) {
        state.adminKey = savedKey;
        await refreshRestaurantsList();
      }
    } catch (_) {
      clearAdminSession();
    }
  }

  document.addEventListener('DOMContentLoaded', boot);
})();
