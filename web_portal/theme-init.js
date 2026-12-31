(function () {
  'use strict';
  try {
    var saved = window.localStorage.getItem('dawatos_portal_theme');
    var theme = 'light';
    if (saved === 'light' || saved === 'dark') {
      theme = saved;
    } else if (
      window.matchMedia &&
      window.matchMedia('(prefers-color-scheme: dark)').matches
    ) {
      theme = 'dark';
    }
    document.documentElement.setAttribute('data-theme', theme);
  } catch (_) {
    document.documentElement.setAttribute('data-theme', 'light');
  }
})();
