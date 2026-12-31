(function () {
  'use strict';
  try {
    var saved = window.localStorage.getItem('pg_customer_theme');
    var theme = 'light';
    if (saved === 'light' || saved === 'dark') {
      theme = saved;
    }
    document.documentElement.setAttribute('data-theme', theme);
  } catch (_) {
    document.documentElement.setAttribute('data-theme', 'light');
  }
})();
