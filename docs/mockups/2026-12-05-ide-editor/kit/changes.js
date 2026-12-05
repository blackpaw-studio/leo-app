// Changes review building blocks shared by screens 5, 7 and 8.
(() => {
  const { ic } = IDE;
  const FILES = [
    { st: 'M', name: 'LeoEditorTabs.swift', path: 'macos/…/Leo/Editor', a: 38, d: 14, unc: true, cm: 1 },
    { st: 'A', name: 'LeoClosedTabStack.swift', path: 'macos/…/Leo/Editor', a: 46, d: 0, viewed: true },
    { st: 'M', name: 'LeoEditorTabsViewController.swift', path: 'macos/…/Editor/UI', a: 21, d: 9, unc: true },
    { st: 'M', name: 'LeoEditorTabsTests.swift', path: 'macos/Tests/LeoTests', a: 33, d: 2, unc: true, cm: 1 },
    { st: 'M', name: 'LeoMenuCommands.swift', path: 'macos/…/Features/Leo', a: 4, d: 1, viewed: true },
    { st: 'D', name: 'LeoEditorLegacyTabCache.swift', path: 'macos/…/Leo/Editor', a: 0, d: 11 },
  ];
  const fileRow = (f, sel) => `<div class="cf ${f.st} ${sel ? 'sel' : ''}"><span class="vw ${f.viewed ? 'on' : ''}" title="Viewed"></span>${ic('swiftf', 'sw')}
    <span class="tt"><b>${f.name}</b><small>${f.path}</small></span>
    ${f.cm ? `<span class="cm">${ic('comment')}${f.cm}</span>` : ''}${f.unc ? '<span class="unc" title="Has uncommitted edits"></span>' : ''}
    <span class="cnt"><span class="a">+${f.a}</span><br><span class="d">−${f.d}</span></span><span class="st">${f.st}</span></div>`;

  // opts: sel (index), scope {b, s, open}, foot (html|null), loading (number of loaded rows)
  IDE.changesNav = ({ sel = 0, scope = {}, foot, loading } = {}) => {
    const sc = { b: 'All changes', s: 'main…feat/reopen-tab + uncommitted', ...scope };
    const rows = loading == null ? FILES.map((f, i) => fileRow(f, i === sel)).join('')
      : FILES.slice(0, loading).map((f, i) => fileRow(f, i === sel)).join('') +
        Array.from({ length: 6 - loading }, (_, i) => `<div class="cf"><span class="vw" style="opacity:.4"></span><span class="tt" style="gap:6px"><span class="sk" style="width:${[150, 120, 170, 110][i % 4]}px"></span><span class="sk" style="width:${[90, 110, 80, 100][i % 4]}px;height:7px"></span></span></div>`).join('');
    const defaultFoot = `<div class="commit" style="gap:6px"><div class="row3"><span class="unc" style="width:6px;height:6px;border-radius:50%;background:var(--orange)"></span>3 files have uncommitted edits<span class="grow"></span><span class="btn plain">Commit…</span></div></div>`;
    return IDE.navbar('changes') + `
      <div class="scope ${sc.open ? 'open' : ''}">${ic('plusminus')}<span class="tt"><b>${sc.b}</b><small>${sc.s}</small></span>${ic('updown')}</div>
      <div class="sumline">${loading == null ? `6 files <span class="a">+142</span><span class="d">−37</span><span class="r">2 of 6 viewed</span>` : 'Loading 6 files…'}</div>
      <div class="nav-scroll" style="padding-top:0">${rows}</div>${foot === null ? '' : foot || defaultFoot}`;
  };

  // Diff file header with view toggle, hunk navigation, Viewed and Open in Editor.
  IDE.diffHead = ({ name = 'LeoEditorTabs.swift', path = 'macos/Sources/Features/Leo/Editor/', a = 38, d = 14, mode = 'split', you = false, dim = false, viewed = true } = {}) => `
    <div class="dfile" ${dim ? 'style="opacity:.6"' : ''}>${ic('swiftf', 'sw')}<span><span class="path">${path}</span><b>${name}</b></span>
      <span class="cnt"><span class="a">+${a}</span> <span class="d">−${d}</span></span>
      ${you ? '<span class="tag you">Edited by you · unsaved</span>' : ''}
      <span class="r">
        <span class="seg glass" style="box-shadow:none;background:var(--fill)"><span class="${mode === 'split' ? 'on' : ''}">${ic('splitv')}Side by Side</span><span class="${mode === 'inline' ? 'on' : ''}">${ic('inline')}Inline</span></span>
        <span class="fctl"><span class="navb"><span>${ic('chevU')}</span><span>${ic('chevD')}</span></span></span>
        ${viewed ? '<span class="meta" style="font-size:12px;color:var(--label)"><span class="chk"></span>Viewed</span>' : ''}
        <span class="btn">${ic('goto')}Open in Editor</span>
      </span></div>`;
})();
