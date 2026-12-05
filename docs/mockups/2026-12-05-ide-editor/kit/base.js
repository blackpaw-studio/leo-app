// Shared artboard skeleton: IDE.page({...}) fills <div class="stage"> with the window and standard columns.
(() => {
  const { ic } = IDE;
  const filesNav = (sel) => IDE.navbar('files') +
    `<div class="nav-root">${ic('server')}leo-app<span class="r">${ic('branch')}feat/reopen-tab</span></div>` +
    `<div class="nav-scroll">${IDE.FILE_TREE(sel)}</div>` +
    `<div class="nav-foot"><span class="search">${ic('filter')}Filter</span>${ic('plusminus', 'on')}</div>`;
  // opts: side (bool|object), tb (toolbar opts), nav (html; default files tree), ed (html), dock ('collapsed'|'open'|null), dockH, overlay (html), w, h
  IDE.page = (o) => {
    const side = o.side === false ? '' : `<aside class="side">${IDE.sidebar(o.side || {})}</aside>`;
    const nav = o.nav === null ? '' : `<nav class="nav">${o.nav || filesNav()}</nav>`;
    const dock = !o.dock ? '' : `<div class="dock ${o.dock === 'collapsed' ? 'collapsed' : ''}" style="--dock-h:${o.dockH || 262}px">${IDE.dockTabs('agent', o.dock === 'collapsed', o.dockNote)}${o.dock === 'collapsed' ? '' : IDE.TERM()}</div>`;
    document.querySelector('.stage').innerHTML = `
      <div class="window ide" style="--w:${o.w || 1440}px; --h:${o.h || 900}px">${side}
        <div class="main"><header class="tb">${IDE.toolbar(o.tb || {})}</header>
          <div class="body">${nav}<div class="stack"><div class="edcol">${o.ed || ''}</div>${dock}</div>${o.right || ''}${o.overlay || ''}</div>
        </div>${o.windowOverlay || ''}
      </div>`;
  };
  IDE.filesNav = filesNav;
})();
