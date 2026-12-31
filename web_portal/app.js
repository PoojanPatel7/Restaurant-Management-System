(function () {
  'use strict';

  var THEME_KEY = 'dawatos_portal_theme';
  var SESSION_KEY = 'dawatos_portal_session';
  var DEVICE_KEY = 'dawatos_portal_device_id';

  var SUN_SVG =
    '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><circle cx="12" cy="12" r="4"/><path d="M12 2v2"/><path d="M12 20v2"/><path d="m4.93 4.93 1.41 1.41"/><path d="m17.66 17.66 1.41 1.41"/><path d="M2 12h2"/><path d="M20 12h2"/><path d="m6.34 17.66-1.41 1.41"/><path d="m19.07 4.93-1.41 1.41"/></svg>';
  var MOON_SVG =
    '<svg width="16" height="16" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"><path d="M12 3a6 6 0 0 0 9 9 9 9 0 1 1-9-9Z"/></svg>';

  var APP_CONFIG = {
    apiBaseUrl: 'https://api.dawatos.in',
    defaultMenuBaseUrl: 'https://order.dawatos.in',
    turnstileSiteKey: '',
    windowsDownloadUrl: '#',
    androidDownloadUrl: '#',
    supportWhatsapp: '+91 00000 00000',
    brandName: 'Dawatos'
  };

  var state = {
    tab: 'register',
    session: null,
    refreshInFlight: null,
    coldTimer: null,
    pendingRequests: 0,
    turnstile: {
      scriptLoaded: false,
      regWidgetId: null,
      regToken: '',
      resetWidgetId: null,
      resetToken: ''
    }
  };

  var GSTIN_RE = /^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z][1-9A-Z]Z[0-9A-Z]$/;
  var PIN_RE = /^\d{4,6}$/;
  var WEAK_PINS = {
    '0000': true,
    '1111': true,
    '1234': true,
    '4321': true,
    '000000': true,
    '123456': true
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

  function getDeviceId() {
    try {
      var id = window.sessionStorage.getItem(DEVICE_KEY);
      if (id && id.length >= 8) return id;
      var generated =
        typeof crypto !== 'undefined' && crypto.randomUUID
          ? 'web-' + crypto.randomUUID()
          : 'web-' + Date.now() + '-' + Math.random().toString(36).slice(2, 10);
      window.sessionStorage.setItem(DEVICE_KEY, generated);
      return generated;
    } catch (_) {
      return 'web-portal-' + Date.now();
    }
  }

  function loadSession() {
    try {
      var raw = window.sessionStorage.getItem(SESSION_KEY);
      if (!raw) return null;
      var parsed = JSON.parse(raw);
      if (!parsed || !parsed.access_token || !parsed.restaurant) return null;
      return parsed;
    } catch (_) {
      return null;
    }
  }

  function saveSession(sessionObj) {
    state.session = sessionObj;
    try {
      if (sessionObj) {
        window.sessionStorage.setItem(SESSION_KEY, JSON.stringify(sessionObj));
      } else {
        window.sessionStorage.removeItem(SESSION_KEY);
      }
    } catch (_) {
      // Ignore storage failures cleanly
    }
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
      btn.setAttribute('aria-label', cur === 'dark' ? 'Switch to light theme' : 'Switch to dark theme');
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

  async function extractErrorDetail(resp) {
    try {
      var data = await resp.json();
      if (typeof data.detail === 'string') return data.detail;
      if (Array.isArray(data.detail) && data.detail.length > 0) {
        return data.detail
          .map(function (d) {
            return d.msg || JSON.stringify(d);
          })
          .join('; ');
      }
      if (typeof data.message === 'string') return data.message;
    } catch (_) {}
    return 'Request failed with status ' + resp.status;
  }

  async function refreshSessionTokens() {
    if (state.refreshInFlight) return state.refreshInFlight;
    if (!state.session || !state.session.refresh_token) return false;

    state.refreshInFlight = (async function () {
      try {
        var resp = await window.fetch(APP_CONFIG.apiBaseUrl + '/api/v1/auth/refresh', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            refresh_token: state.session.refresh_token,
            device_id: state.session.device_id || getDeviceId()
          })
        });
        if (!resp.ok) return false;
        var data = await resp.json();
        var updated = Object.assign({}, state.session, {
          access_token: data.access_token || data.token,
          refresh_token: data.refresh_token || state.session.refresh_token
        });
        saveSession(updated);
        return true;
      } catch (_) {
        return false;
      } finally {
        state.refreshInFlight = null;
      }
    })();

    return state.refreshInFlight;
  }

  async function apiFetch(path, options) {
    var opts = options || {};
    var headers = Object.assign({}, opts.headers || {});
    if (opts.json !== undefined) {
      headers['Content-Type'] = 'application/json';
    }
    if (opts.auth && state.session && state.session.access_token) {
      headers.Authorization = 'Bearer ' + state.session.access_token;
    }

    var reqInit = {
      method: opts.method || 'GET',
      headers: headers,
      body: opts.json !== undefined ? JSON.stringify(opts.json) : opts.body
    };

    beginRequestUi();
    try {
      var resp = await window.fetch(APP_CONFIG.apiBaseUrl + path, reqInit);
      if (resp.status === 401 && opts.auth && !opts._retried) {
        var refreshed = await refreshSessionTokens();
        if (refreshed) {
          return apiFetch(path, Object.assign({}, opts, { _retried: true }));
        }
        saveSession(null);
        renderView();
        setTab('login');
        showToast('Session expired. Please sign in again.', 'error');
        throw new Error('Session expired. Please sign in again.');
      }
      if (!resp.ok) {
        var httpErr = new Error(await extractErrorDetail(resp));
        httpErr.status = resp.status;
        throw httpErr;
      }
      return await resp.json();
    } finally {
      endRequestUi();
    }
  }

  async function loadConfig() {
    try {
      var resp = await window.fetch('/config.json', { cache: 'no-store' });
      if (!resp.ok) return;
      var cfg = await resp.json();
      if (cfg && typeof cfg === 'object') {
        if (cfg.apiBaseUrl) APP_CONFIG.apiBaseUrl = trimTrailingSlash(cfg.apiBaseUrl);
        if (cfg.defaultMenuBaseUrl) {
          APP_CONFIG.defaultMenuBaseUrl = trimTrailingSlash(cfg.defaultMenuBaseUrl);
        }
        if (typeof cfg.turnstileSiteKey === 'string') {
          APP_CONFIG.turnstileSiteKey = cfg.turnstileSiteKey.trim();
        }
        if (typeof cfg.windowsDownloadUrl === 'string' && cfg.windowsDownloadUrl.trim()) {
          APP_CONFIG.windowsDownloadUrl = cfg.windowsDownloadUrl.trim();
        }
        if (typeof cfg.androidDownloadUrl === 'string' && cfg.androidDownloadUrl.trim()) {
          APP_CONFIG.androidDownloadUrl = cfg.androidDownloadUrl.trim();
        }
        if (typeof cfg.supportWhatsapp === 'string' && cfg.supportWhatsapp.trim()) {
          APP_CONFIG.supportWhatsapp = cfg.supportWhatsapp.trim();
        }
        if (typeof cfg.brandName === 'string' && cfg.brandName.trim()) {
          APP_CONFIG.brandName = cfg.brandName.trim();
          el('portalBrandName').textContent = APP_CONFIG.brandName + ' Portal';
        }
      }
    } catch (_) {
      // Retain compiled defaults
    }
  }

  function ensureTurnstileWidgets() {
    var key = APP_CONFIG.turnstileSiteKey;
    if (!key) return;
    show(el('regTurnstileWrap'), true);
    show(el('resetTurnstileWrap'), true);

    function mount() {
      if (!window.turnstile) return;
      if (state.turnstile.regWidgetId === null && el('regTurnstileMount')) {
        state.turnstile.regWidgetId = window.turnstile.render('#regTurnstileMount', {
          sitekey: key,
          callback: function (tok) {
            state.turnstile.regToken = tok;
          },
          'expired-callback': function () {
            state.turnstile.regToken = '';
          }
        });
      }
      if (state.turnstile.resetWidgetId === null && el('resetTurnstileMount')) {
        state.turnstile.resetWidgetId = window.turnstile.render('#resetTurnstileMount', {
          sitekey: key,
          callback: function (tok) {
            state.turnstile.resetToken = tok;
          },
          'expired-callback': function () {
            state.turnstile.resetToken = '';
          }
        });
      }
    }

    if (window.turnstile) {
      mount();
      return;
    }
    if (state.turnstile.scriptLoaded) return;
    state.turnstile.scriptLoaded = true;
    var s = document.createElement('script');
    s.src = 'https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit';
    s.async = true;
    s.defer = true;
    s.addEventListener('load', mount);
    document.head.appendChild(s);
  }

  function setTab(nextTab) {
    state.tab = nextTab;
    var tabs = [
      { key: 'register', btn: 'tabRegisterBtn', panel: 'panelRegister' },
      { key: 'login', btn: 'tabLoginBtn', panel: 'panelLogin' },
      { key: 'reset', btn: 'tabResetBtn', panel: 'panelReset' }
    ];
    tabs.forEach(function (item) {
      var active = item.key === nextTab;
      var btn = el(item.btn);
      if (btn) {
        btn.classList.toggle('active', active);
        btn.setAttribute('aria-selected', active ? 'true' : 'false');
      }
      show(el(item.panel), active);
    });
  }

  function computeEffectiveMenuUrl(rest) {
    var slug = encodeURIComponent(rest.slug || '');
    if (rest.menu_url_mode === 'custom_cloudflare' && rest.custom_menu_url) {
      return trimTrailingSlash(rest.custom_menu_url) + '/r/' + slug;
    }
    return APP_CONFIG.defaultMenuBaseUrl + '/r/' + slug;
  }

  function renderDashboard() {
    var sess = state.session;
    if (!sess || !sess.restaurant) return;
    var rest = sess.restaurant;
    var subStatus = String(rest.subscription_status || sess.subscription_status || 'trial').toLowerCase();
    var pairingCode = sess.pairing_code || rest.pairing_code || '---';

    el('dashRestName').textContent = rest.name || 'Restaurant';
    el('dashLocation').textContent =
      (rest.city || 'Ahmedabad') + ', IN-' + (rest.state_code || '24');
    el('dashSlug').textContent = rest.slug || '-';

    el('dashPlanBadge').textContent = String(rest.plan_tier || 'trial').toUpperCase();
    var statusBadge = el('dashStatusBadge');
    statusBadge.textContent = subStatus;
    statusBadge.className = 'badge ' + subStatus;

    var expEl = el('dashExpiryLine');
    if (rest.subscription_expires_at) {
      expEl.textContent =
        'Subscription valid until: ' + String(rest.subscription_expires_at).slice(0, 10);
    } else {
      expEl.textContent = 'Manage terminal pairing, hosted menu routing, and JSON archives.';
    }

    var alertEl = el('subAlertBanner');
    if (subStatus === 'suspended') {
      alertEl.className = 'alert danger';
      alertEl.textContent =
        'Subscription suspended: POS sync and menu routing edits are paused until renewal. You can still download your Full JSON Archive below.';
      show(alertEl, true);
    } else if (subStatus === 'grace') {
      alertEl.className = 'alert warning';
      alertEl.textContent =
        'Subscription is in grace period. Please settle renewal soon to avoid interruption.';
      show(alertEl, true);
    } else {
      show(alertEl, false);
    }

    // Onboarding checklist
    var step = rest.onboarding_step || 'registered';
    el('stepPaired').classList.toggle(
      'done',
      step === 'device_paired' || step === 'menu_linked' || step === 'live'
    );
    el('stepMenu').classList.toggle(
      'done',
      step === 'menu_linked' || step === 'live' || rest.menu_url_mode === 'custom_cloudflare'
    );

    // Pairing Code + QR
    el('dashPairingCode').textContent = pairingCode;
    var pairPayload = JSON.stringify({
      type: 'PLATEGRID_PAIR',
      api_url: APP_CONFIG.apiBaseUrl,
      pairing_code: pairingCode
    });
    var qrBox = el('pairQrContainer');
    if (qrBox && window.PlateGridQR) {
      qrBox.innerHTML = window.PlateGridQR.renderSvg(pairPayload);
    }

    // Menu URL card
    var isCustom = rest.menu_url_mode === 'custom_cloudflare' && Boolean(rest.custom_menu_url);
    el('menuModeBadge').textContent = isCustom ? 'Custom Cloudflare' : 'Platform Default';
    el('menuModeBadge').className = 'badge ' + (isCustom ? 'active' : 'trial');
    el('customMenuUrlInput').value = rest.custom_menu_url || '';

    var effectiveUrl = computeEffectiveMenuUrl(rest);
    var linkEl = el('effectiveMenuLink');
    linkEl.href = effectiveUrl;
    linkEl.textContent = effectiveUrl;

    var isSuspended = subStatus === 'suspended';
    el('customMenuUrlInput').disabled = isSuspended;
    el('saveCustomMenuBtn').disabled = isSuspended;
    el('useDefaultMenuBtn').disabled = isSuspended;

    // Downloads & Support
    el('windowsDownloadBtn').href = APP_CONFIG.windowsDownloadUrl || '#';
    el('androidDownloadBtn').href = APP_CONFIG.androidDownloadUrl || '#';
    el('supportContactLine').textContent =
      'Need onboarding help? Contact ' +
      APP_CONFIG.brandName +
      ' Support on WhatsApp: ' +
      APP_CONFIG.supportWhatsapp;
  }

  function renderView() {
    var loggedIn = Boolean(state.session && state.session.access_token && state.session.restaurant);
    show(el('authShell'), !loggedIn);
    show(el('dashboardShell'), loggedIn);
    show(el('signOutBtn'), loggedIn);
    if (loggedIn) {
      renderDashboard();
    }
  }

  function wireValidationHints() {
    var gstinInput = el('regGstin');
    var gstinHint = el('regGstinHint');
    var pinInput = el('regPin');
    var pinHint = el('regPinHint');

    if (gstinInput && gstinHint) {
      gstinInput.addEventListener('input', function () {
        var val = gstinInput.value.trim().toUpperCase();
        gstinInput.value = val;
        if (!val) {
          gstinHint.textContent = 'Leave blank if unregistered; verified automatically if entered.';
          gstinHint.className = 'field-hint';
        } else if (GSTIN_RE.test(val)) {
          gstinHint.textContent = 'Valid 15-character GSTIN format.';
          gstinHint.className = 'field-hint';
        } else {
          gstinHint.textContent = 'Invalid GSTIN format (expected 15 chars, e.g. 24ABCDE1234F1Z5).';
          gstinHint.className = 'field-hint error';
        }
      });
    }

    if (pinInput && pinHint) {
      pinInput.addEventListener('input', function () {
        var val = pinInput.value.trim();
        if (!val) {
          pinHint.textContent = 'Used by owner/admin on POS terminals (avoid 1234/0000).';
          pinHint.className = 'field-hint';
        } else if (!PIN_RE.test(val)) {
          pinHint.textContent = 'Staff PIN must be 4 to 6 numeric digits.';
          pinHint.className = 'field-hint error';
        } else if (WEAK_PINS[val] || /^(\d)\1+$/.test(val)) {
          pinHint.textContent = 'PIN is too predictable. Choose a non-repeating 4-6 digit PIN.';
          pinHint.className = 'field-hint error';
        } else {
          pinHint.textContent = 'Strong 4-6 digit owner PIN.';
          pinHint.className = 'field-hint';
        }
      });
    }
  }

  function wireAuthHandlers() {
    ['tabRegisterBtn', 'tabLoginBtn', 'tabResetBtn'].forEach(function (id) {
      var b = el(id);
      if (b) {
        b.addEventListener('click', function () {
          setTab(b.getAttribute('data-tab') || 'register');
        });
      }
    });

    el('goResetBtn').addEventListener('click', function () {
      var loginEmail = el('loginEmail').value.trim();
      if (loginEmail && !el('resetEmail').value) {
        el('resetEmail').value = loginEmail;
      }
      setTab('reset');
    });

    el('registerForm').addEventListener('submit', async function (ev) {
      ev.preventDefault();
      var errBox = el('registerError');
      show(errBox, false);

      var name = el('regRestaurantName').value.trim();
      var ownerName = el('regOwnerName').value.trim();
      var phone = el('regPhone').value.trim();
      var email = el('regEmail').value.trim();
      var password = el('regPassword').value;
      var pin = el('regPin').value.trim();
      var city = el('regCity').value.trim() || 'Ahmedabad';
      var stateCode = el('regStateCode').value.trim().toUpperCase() || '24';
      var gstin = el('regGstin').value.trim().toUpperCase();

      if (name.length < 2 || ownerName.length < 2 || !email || phone.length < 7) {
        errBox.textContent = 'Please complete all required restaurant and owner fields.';
        show(errBox, true);
        return;
      }
      if (password.length < 8) {
        errBox.textContent = 'Password must be at least 8 characters.';
        show(errBox, true);
        return;
      }
      if (!PIN_RE.test(pin) || WEAK_PINS[pin] || /^(\d)\1+$/.test(pin)) {
        errBox.textContent = 'Please choose a strong non-repeating 4-6 digit owner PIN.';
        show(errBox, true);
        return;
      }
      if (gstin && !GSTIN_RE.test(gstin)) {
        errBox.textContent = 'GSTIN must match standard 15-character format (e.g. 24ABCDE1234F1Z5).';
        show(errBox, true);
        return;
      }

      var submitBtn = el('registerSubmitBtn');
      submitBtn.disabled = true;
      try {
        var payload = {
          restaurant_name: name,
          owner_name: ownerName,
          email: email,
          phone: phone,
          password: password,
          pin: pin,
          city: city,
          state_code: stateCode,
          gstin: gstin,
          device_id: getDeviceId(),
          device_name: 'Dawatos Web Portal',
          platform: 'web'
        };
        if (APP_CONFIG.turnstileSiteKey && state.turnstile.regToken) {
          payload.turnstile_token = state.turnstile.regToken;
        }
        var data = await apiFetch('/api/v1/public/register', {
          method: 'POST',
          json: payload
        });
        saveSession({
          access_token: data.access_token || data.token,
          refresh_token: data.refresh_token,
          device_id: data.device_id || getDeviceId(),
          pairing_code: data.pairing_code,
          subscription_status: data.restaurant ? data.restaurant.subscription_status : 'trial',
          restaurant: data.restaurant
        });
        renderView();
        showToast('Workspace created! Scan your Pairing QR inside Counter & Waiter POS.', 'success');
      } catch (err) {
        errBox.textContent = err.message || 'Registration failed.';
        show(errBox, true);
        if (window.turnstile && state.turnstile.regWidgetId !== null) {
          window.turnstile.reset(state.turnstile.regWidgetId);
          state.turnstile.regToken = '';
        }
      } finally {
        submitBtn.disabled = false;
      }
    });

    el('loginForm').addEventListener('submit', async function (ev) {
      ev.preventDefault();
      var errBox = el('loginError');
      show(errBox, false);

      var email = el('loginEmail').value.trim();
      var password = el('loginPassword').value;
      if (!email || !password) {
        errBox.textContent = 'Enter both owner email and password.';
        show(errBox, true);
        return;
      }

      var submitBtn = el('loginSubmitBtn');
      submitBtn.disabled = true;
      try {
        var data = await apiFetch('/api/v1/auth/owner-login', {
          method: 'POST',
          json: {
            email: email,
            password: password,
            device_id: getDeviceId(),
            device_name: 'Dawatos Web Portal',
            platform: 'web'
          }
        });
        saveSession({
          access_token: data.access_token || data.token,
          refresh_token: data.refresh_token,
          device_id: data.device_id || getDeviceId(),
          pairing_code: data.pairing_code,
          subscription_status: data.subscription_status,
          restaurant: data.restaurant
        });
        el('loginPassword').value = '';
        renderView();
        showToast('Signed in to ' + (data.restaurant ? data.restaurant.name : 'Dawatos'), 'success');
      } catch (err) {
        errBox.textContent = err.message || 'Invalid credentials.';
        show(errBox, true);
      } finally {
        submitBtn.disabled = false;
      }
    });

    el('resetRequestForm').addEventListener('submit', async function (ev) {
      ev.preventDefault();
      var alertEl = el('resetRequestAlert');
      var email = el('resetEmail').value.trim();
      if (!email) {
        alertEl.className = 'alert danger';
        alertEl.textContent = 'Please enter your registered owner email.';
        show(alertEl, true);
        return;
      }

      var btn = el('resetRequestBtn');
      btn.disabled = true;
      try {
        var payload = { email: email };
        if (APP_CONFIG.turnstileSiteKey && state.turnstile.resetToken) {
          payload.turnstile_token = state.turnstile.resetToken;
        }
        var data = await apiFetch('/api/v1/public/password-reset/request', {
          method: 'POST',
          json: payload
        });
        alertEl.className = 'alert success';
        alertEl.textContent = data.message || 'If an owner account exists, a reset code has been sent.';
        show(alertEl, true);
        show(el('resetConfirmForm'), true);
      } catch (err) {
        alertEl.className = 'alert danger';
        alertEl.textContent = err.message || 'Could not request reset code.';
        show(alertEl, true);
      } finally {
        btn.disabled = false;
      }
    });

    el('resetBackBtn').addEventListener('click', function () {
      show(el('resetConfirmForm'), false);
      show(el('resetConfirmError'), false);
    });

    el('resetConfirmForm').addEventListener('submit', async function (ev) {
      ev.preventDefault();
      var errBox = el('resetConfirmError');
      show(errBox, false);

      var email = el('resetEmail').value.trim();
      var otp = el('resetOtp').value.trim();
      var newPassword = el('resetNewPassword').value;
      var confirmPassword = el('resetConfirmPassword').value;

      if (!/^\d{6}$/.test(otp)) {
        errBox.textContent = 'Enter the 6-digit OTP code from your email.';
        show(errBox, true);
        return;
      }
      if (newPassword.length < 8) {
        errBox.textContent = 'New password must be at least 8 characters.';
        show(errBox, true);
        return;
      }
      if (newPassword !== confirmPassword) {
        errBox.textContent = 'Passwords do not match.';
        show(errBox, true);
        return;
      }

      var btn = el('resetConfirmBtn');
      btn.disabled = true;
      try {
        await apiFetch('/api/v1/public/password-reset/confirm', {
          method: 'POST',
          json: {
            email: email,
            otp: otp,
            new_password: newPassword
          }
        });
        el('resetOtp').value = '';
        el('resetNewPassword').value = '';
        el('resetConfirmPassword').value = '';
        show(el('resetConfirmForm'), false);
        el('loginEmail').value = email;
        setTab('login');
        showToast('Password updated! Sign in with your new password.', 'success');
      } catch (err) {
        errBox.textContent = err.message || 'Reset confirmation failed.';
        show(errBox, true);
      } finally {
        btn.disabled = false;
      }
    });
  }

  function wireDashboardHandlers() {
    el('signOutBtn').addEventListener('click', async function () {
      if (state.session && state.session.access_token) {
        try {
          await window.fetch(APP_CONFIG.apiBaseUrl + '/api/v1/auth/logout', {
            method: 'POST',
            headers: {
              'Content-Type': 'application/json',
              Authorization: 'Bearer ' + state.session.access_token
            },
            body: JSON.stringify({
              refresh_token: state.session.refresh_token || null
            })
          });
        } catch (_) {}
      }
      saveSession(null);
      renderView();
      setTab('login');
      showToast('Signed out of Dawatos Portal.', 'success');
    });

    el('dashRefreshBtn').addEventListener('click', async function () {
      if (!state.session) return;
      try {
        var cfg = await apiFetch('/api/v1/config', { auth: true });
        saveSession(
          Object.assign({}, state.session, {
            pairing_code: cfg.pairing_code || state.session.pairing_code,
            subscription_status: cfg.subscription_status || state.session.subscription_status,
            restaurant: cfg
          })
        );
        renderDashboard();
        showToast('Workspace refreshed.', 'success');
      } catch (err) {
        showToast(err.message || 'Unable to refresh config right now.', 'error');
      }
    });

    el('copyPairingCodeBtn').addEventListener('click', async function () {
      var code = el('dashPairingCode').textContent || '';
      try {
        await navigator.clipboard.writeText(code);
        showToast('Copied pairing code: ' + code, 'success');
      } catch (_) {
        showToast('Pairing code: ' + code);
      }
    });

    el('copyPairingPayloadBtn').addEventListener('click', async function () {
      var code = el('dashPairingCode').textContent || '';
      var payload = JSON.stringify({
        type: 'PLATEGRID_PAIR',
        api_url: APP_CONFIG.apiBaseUrl,
        pairing_code: code
      });
      try {
        await navigator.clipboard.writeText(payload);
        showToast('Copied PLATEGRID_PAIR QR JSON payload.', 'success');
      } catch (_) {
        showToast('Copy not supported in this browser.', 'error');
      }
    });

    el('menuUrlForm').addEventListener('submit', async function (ev) {
      ev.preventDefault();
      var errBox = el('menuUrlError');
      show(errBox, false);
      var raw = el('customMenuUrlInput').value.trim();
      if (!raw) {
        errBox.textContent = 'Enter a valid HTTPS Cloudflare Pages URL (or click Use Platform Default).';
        show(errBox, true);
        return;
      }

      var btn = el('saveCustomMenuBtn');
      btn.disabled = true;
      try {
        var updated = await apiFetch('/api/v1/config', {
          method: 'PUT',
          auth: true,
          json: {
            custom_menu_url: raw,
            menu_url_mode: 'custom_cloudflare'
          }
        });
        saveSession(Object.assign({}, state.session, { restaurant: updated }));
        renderDashboard();
        showToast('Custom Cloudflare menu URL saved.', 'success');
      } catch (err) {
        errBox.textContent = err.message || 'Failed to update menu URL.';
        show(errBox, true);
      } finally {
        btn.disabled = false;
      }
    });

    el('useDefaultMenuBtn').addEventListener('click', async function () {
      var errBox = el('menuUrlError');
      show(errBox, false);
      var btn = el('useDefaultMenuBtn');
      btn.disabled = true;
      try {
        var updated = await apiFetch('/api/v1/config', {
          method: 'PUT',
          auth: true,
          json: {
            custom_menu_url: '',
            menu_url_mode: 'platform_default'
          }
        });
        saveSession(Object.assign({}, state.session, { restaurant: updated }));
        renderDashboard();
        showToast('Switched to Dawatos platform default menu URL.', 'success');
      } catch (err) {
        errBox.textContent = err.message || 'Failed to reset menu URL.';
        show(errBox, true);
      } finally {
        btn.disabled = false;
      }
    });

    ['windowsDownloadBtn', 'androidDownloadBtn'].forEach(function (id) {
      var link = el(id);
      if (!link) return;
      link.addEventListener('click', function (ev) {
        var href = link.getAttribute('href') || '';
        if (!href || href === '#') {
          ev.preventDefault();
          showToast(
            'Installer URL not configured yet. Contact ' +
              APP_CONFIG.brandName +
              ' support: ' +
              APP_CONFIG.supportWhatsapp
          );
        }
      });
    });

    el('downloadArchiveBtn').addEventListener('click', async function () {
      var btn = el('downloadArchiveBtn');
      btn.disabled = true;
      try {
        var archive = await apiFetch('/api/v1/backups/archive.json', { auth: true });
        var slug =
          (state.session && state.session.restaurant && state.session.restaurant.slug) ||
          'restaurant';
        var dateTag = new Date().toISOString().slice(0, 10);
        var blob = new Blob([JSON.stringify(archive, null, 2)], { type: 'application/json' });
        var url = URL.createObjectURL(blob);
        var a = document.createElement('a');
        a.href = url;
        a.download = 'dawatos-' + slug + '-archive-' + dateTag + '.json';
        document.body.appendChild(a);
        a.click();
        document.body.removeChild(a);
        window.setTimeout(function () {
          URL.revokeObjectURL(url);
        }, 1500);
        showToast('Downloaded full JSON archive backup.', 'success');
      } catch (err) {
        showToast(err.message || 'Failed to export JSON archive.', 'error');
      } finally {
        btn.disabled = false;
      }
    });
  }

  async function boot() {
    initThemeToggle();
    wireValidationHints();
    wireAuthHandlers();
    wireDashboardHandlers();
    await loadConfig();
    ensureTurnstileWidgets();

    state.session = loadSession();
    renderView();
    if (
      state.session &&
      state.session.restaurant &&
      String(state.session.restaurant.subscription_status || '').toLowerCase() !== 'suspended'
    ) {
      try {
        var fresh = await apiFetch('/api/v1/config', { auth: true });
        saveSession(
          Object.assign({}, state.session, {
            pairing_code: fresh.pairing_code || state.session.pairing_code,
            subscription_status: fresh.subscription_status || state.session.subscription_status,
            restaurant: fresh
          })
        );
        renderDashboard();
      } catch (err) {
        if (
          err &&
          (err.status === 402 ||
            err.status === 403 ||
            /suspend|subscription/i.test(err.message || ''))
        ) {
          var nextRest = Object.assign({}, state.session.restaurant, {
            subscription_status: 'suspended'
          });
          saveSession(
            Object.assign({}, state.session, {
              subscription_status: 'suspended',
              restaurant: nextRest
            })
          );
          renderDashboard();
        }
      }
    }
  }

  document.addEventListener('DOMContentLoaded', boot);
})();
