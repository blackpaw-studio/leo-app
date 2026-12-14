// SF Symbol stand-ins (16pt grid, stroke = currentColor). Replaces <i class="ic" data-i="name">.
// ?theme=dark flips the tokens so one artboard file renders both appearances.
(() => {
  const S = {
    gear: '<circle cx="8" cy="8" r="2.3"/><path d="M8 1.6v1.8M8 12.6v1.8M1.6 8h1.8M12.6 8h1.8M3.5 3.5l1.3 1.3M11.2 11.2l1.3 1.3M3.5 12.5l1.3-1.3M11.2 4.8l1.3-1.3"/><circle cx="8" cy="8" r="4.6"/>',
    puzzle: '<path d="M3 5.5h2.2a1.5 1.5 0 1 1 3 0H10.5v2.3a1.5 1.5 0 1 1 0 3V13H3z"/>',
    bell: '<path d="M4 11.5V7.2a4 4 0 0 1 8 0v4.3l1.2 1.2H2.8z"/><path d="M6.6 14a1.5 1.5 0 0 0 2.8 0"/>',
    laptop: '<rect x="3" y="3.5" width="10" height="7" rx="1"/><path d="M1.5 12.5h13"/>',
    server: '<rect x="2.5" y="2.5" width="11" height="4.5" rx="1.2"/><rect x="2.5" y="9" width="11" height="4.5" rx="1.2"/><path d="M5 4.75h.01M5 11.25h.01"/>',
    chevR: '<path d="M6 3l5 5-5 5"/>',
    chevD: '<path d="M3 6l5 5 5-5"/>',
    plus: '<path d="M8 2.5v11M2.5 8h11"/>',
    iphone: '<rect x="4.2" y="1.5" width="7.6" height="13" rx="1.8"/><path d="M7 3.4h2"/>',
    iphoneSlash: '<rect x="4.2" y="1.5" width="7.6" height="13" rx="1.8"/><path d="M7 3.4h2M1.8 1.8l12.4 12.4"/>',
    check: '<path d="M3 8.5l3.2 3L13 4.5"/>',
    checkCircle: '<circle cx="8" cy="8" r="6.2"/><path d="M5.2 8.2l2 2 3.7-4"/>',
    warn: '<path d="M8 2l6.3 11H1.7z"/><path d="M8 6.5v3M8 11.5h.01"/>',
    moon: '<path d="M12.8 10.2A5.6 5.6 0 0 1 5.8 3.2a5.6 5.6 0 1 0 7 7z"/>',
    sparkles: '<path d="M6.5 2l1.1 3.4L11 6.5 7.6 7.6 6.5 11 5.4 7.6 2 6.5l3.4-1.1z"/><path d="M12 9.5l.6 1.9 1.9.6-1.9.6-.6 1.9-.6-1.9-1.9-.6 1.9-.6z"/>',
    search: '<circle cx="7" cy="7" r="4.5"/><path d="M10.4 10.4L14 14"/>',
    terminal: '<rect x="1.8" y="2.8" width="12.4" height="10.4" rx="2"/><path d="M4.5 6.5l2 1.8-2 1.8M8 10.2h3.5"/>',
    reload: '<path d="M13 8a5 5 0 1 1-1.5-3.6"/><path d="M12 1.8v2.8H9.2"/>',
    inbox: '<path d="M2 9l1.8-5.5h8.4L14 9v3.5H2z"/><path d="M2 9h3.5l1 1.5h3l1-1.5H14"/>',
  };
  const render = (el) => {
    const body = S[el.dataset.i] || '';
    const width = el.dataset.w || 1.5;
    el.innerHTML = '<svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="' + width +
      '" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' + body + '</svg>';
  };
  const q = new URLSearchParams(location.search);
  if (q.get('theme')) document.documentElement.dataset.theme = q.get('theme');
  document.querySelectorAll('.ic[data-i]').forEach(render);
})();
