// Paint the cached account theme before Flutter's first frame. No network request.
(() => {
  const themes = {
    "Sombre": {"background":"#000000","primary":"#e5e7eb","track":"#4b556361"},
    "Clair": {"background":"#f6f8fc","primary":"#2563eb","track":"#7a849661"},
    "Graphite": {"background":"#f4f5f7","primary":"#475569","track":"#7b819061"},
    "Foret": {"background":"#0f1511","primary":"#9ccfa4","track":"#78887961"},
    "Ocean": {"background":"#0b1418","primary":"#7ad7e4","track":"#6f899061"},
    "Amethyste": {"background":"#15111b","primary":"#c7a2ff","track":"#8c7d9861"}
  };
  const aliases = {"CrÃ©puscule":"Sombre","Crépuscule":"Sombre","Crepuscule":"Sombre","Printemps":"Foret","Forêt":"Foret","Améthyste":"Amethyste"};
  let name = 'Sombre';
  try {
    const stored = JSON.parse(localStorage.getItem('flutter.theme'));
    if (typeof stored === 'string') name = stored.trim();
  } catch (_) { /* Storage can be unavailable; retain the default theme. */ }
  name = aliases[name] || name;
  const palette = Object.hasOwn(themes, name) ? themes[name] : themes.Sombre;
  for (const [key, color] of Object.entries(palette)) {
    document.documentElement.style.setProperty('--mysold-startup-' + key, color);
  }
  document.querySelector('meta[name="theme-color"]')?.setAttribute('content', palette.background);
})();
