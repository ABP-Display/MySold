// Application pages are selected from the verified session, never a URL fragment.
// Keep navigation away from private/unknown deep links without touching drafts.
(() => {
  const normalize = event => {
    if (!window.location.hash || window.location.hash === '#/') return;
    event?.stopImmediatePropagation();
    // Fixed same-origin destination: query parameters cannot supply a next URL.
    window.location.replace('/');
  };
  window.addEventListener('hashchange', normalize, true);
  normalize();
})();
