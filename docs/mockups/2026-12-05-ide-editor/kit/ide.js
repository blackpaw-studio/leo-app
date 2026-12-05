// IDE mockup kit: window chrome generators, a tiny Swift highlighter, and editor/diff renderers.
// Load before icons.js; each artboard calls IDE.* in an inline script, then icons.js renders the .ic glyphs.
(() => {
  const esc = (s) => s.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  const ic = (name, cls = '') => `<i class="ic ${cls}" data-i="${name}"></i>`;

  // ---------- Highlighter ----------
  const KW = new Set(('import struct class enum final private fileprivate public internal let var func init deinit return if else ' +
    'guard switch case default for in while defer throw throws try await async self Self nil true false static extension ' +
    'protocol where some any weak override mutating inout typealias break continue get set').split(' '));
  const isUpper = (c) => c >= 'A' && c <= 'Z';

  // Highlights one run of text, carrying string/comment mode across marker boundaries.
  const hlRun = (text, st) => {
    let out = '';
    let i = 0;
    const push = (cls, s) => { out += cls ? `<span class="${cls}">${esc(s)}</span>` : esc(s); };
    while (i < text.length) {
      if (st.mode === 'cmt') { push('cm', text.slice(i)); break; }
      if (st.mode === 'str') {
        let j = i;
        while (j < text.length && !(text[j] === '"' && text[j - 1] !== '\\')) j++;
        if (j < text.length) { push('s', text.slice(i, j + 1)); st.mode = 'code'; i = j + 1; } else { push('s', text.slice(i)); i = j; }
        continue;
      }
      const c = text[i];
      if (c === '/' && text[i + 1] === '/') { st.mode = 'cmt'; continue; }
      if (c === '"') { st.mode = 'str'; push('s', '"'); i++; continue; }
      if (/[A-Za-z_@]/.test(c)) {
        let j = i + 1;
        while (j < text.length && /\w/.test(text[j])) j++;
        const w = text.slice(i, j);
        const prev = text[i - 1];
        let cls = '';
        if (w[0] === '@') cls = 'at';
        else if (KW.has(w) && prev !== '.') cls = 'k';
        else if (isUpper(w[0])) cls = 'ty';
        else if (text[j] === '(' && prev !== '`') cls = 'fn';
        push(cls, w); i = j; continue;
      }
      if (/\d/.test(c) && !/\w/.test(text[i - 1] || '')) {
        let j = i + 1;
        while (j < text.length && /[\d.]/.test(text[j])) j++;
        push('nu', text.slice(i, j)); i = j; continue;
      }
      push('', c); i++;
    }
    return out;
  };

  // Markers: «c» caret, «s»…«/s» selection, «s2» secondary selection, «m» match, «M» current match,
  // «a»/«d» word add/del, «r»…«/r» replaced (struck), «p»…«/p» replacement, «fold:N» fold pill.
  const hl = (line) => {
    const st = { mode: 'code' };
    return line.split(/«([^»]*)»/).map((part, idx) => {
      if (idx % 2 === 0) return hlRun(part, st);
      if (part === 'c') return '<i class="caret"></i>';
      if (part.startsWith('fold:')) return `<span class="foldpill">··· ${part.slice(5)} line${part.slice(5) === '1' ? '' : 's'}</span>`;
      if (part.startsWith('/')) return '</span>';
      return `<span class="mk-${part}">`;
    }).join('');
  };

  // ---------- Editor ----------
  // line: string | { t, n, bar: add|mod|del, fold: open|closed, cls, ann, annCls }
  const code = (lines, { start = 1, rule } = {}) => {
    let n = start;
    const rows = lines.map((l) => {
      const o = typeof l === 'string' ? { t: l } : l;
      const num = o.n ?? n;
      n = num + 1 + (o.skip || 0);
      return `<div class="ln ${o.cls || ''}"><span class="g">${num}${o.bar ? `<i class="bar ${o.bar}"></i>` : ''}${o.fold ? ic('chevD', `fd ${o.fold}`) : ''}</span>` +
        `<span class="t">${hl(o.t)}${o.ann ? `<span class="ann ${o.annCls || ''}">${o.ann}</span>` : ''}</span></div>`;
    }).join('');
    return `<div class="codev">${rule ? `<div class="rule" style="left:${rule}px"></div>` : ''}${rows}</div>`;
  };

  // ---------- Diffs ----------
  // Side by side row: [type, lnum, ltext, rnum, rtext, extra] where type is ctx | chg | del | add.
  const split = (rows) => rows.map((r) => {
    if (typeof r === 'string') return r; // raw html (hunk headers, comment threads)
    const [type, ln, lt, rn, rt, extra = {}] = r;
    const L = type === 'add' ? 'emp' : type === 'ctx' ? '' : 'del';
    const R = type === 'del' ? 'emp' : type === 'ctx' ? '' : 'add';
    const rcls = `${R} ${extra.you ? 'you' : ''}`;
    return `<div class="drow"><span class="n ${L}">${ln ?? ''}</span><span class="sg ${L}">${L === 'del' ? '−' : ''}</span><span class="c ${L}">${lt != null ? hl(lt) : ''}</span>` +
      `<span class="n mid ${R}">${rn ?? ''}</span><span class="sg ${R}">${R === 'add' ? '+' : ''}</span><span class="c ${rcls}">${rt != null ? hl(rt) : ''}</span></div>`;
  }).join('');

  // Inline row: [type, oldNum, newNum, text] where type is ctx | del | add.
  const inline = (rows) => rows.map((r) => {
    if (typeof r === 'string') return r;
    const [type, o, nn, t, extra = {}] = r;
    const k = type === 'ctx' ? '' : type;
    return `<div class="drow inl"><span class="n ${k}">${o ?? ''}</span><span class="n ${k}">${nn ?? ''}</span><span class="sg ${k}">${type === 'add' ? '+' : type === 'del' ? '−' : ''}</span><span class="c ${k} ${extra.you ? 'you' : ''}">${hl(t)}</span></div>`;
  }).join('');

  const hunk = ({ range, ctx, chip, actions = ['revert', 'stage', 'comment'] }) => {
    const A = {
      revert: `<span class="btn ghost">${ic('revert')}Revert</span>`,
      stage: `<span class="btn">${ic('stage')}Stage</span>`,
      unstage: `<span class="btn">${ic('unstage')}Unstage</span>`,
      comment: `<span class="btn">${ic('comment')}Comment</span>`,
    };
    return `<div class="hunk"><span class="hh">${range}</span><span class="ctx">${ctx}</span>${chip || ''}<span class="r">${actions.map((a) => A[a]).join('')}</span></div>`;
  };

  // ---------- Chrome ----------
  const sidebar = ({ sel = 'leo-app', dionysusOff = false } = {}) => {
    const row = ([cls, icon, name, time, detail]) => `
      <div class="row ${cls} ${name === sel ? 'sel' : ''}">${ic(icon)}<span class="nm">${name}</span><span class="t">${time}</span>${detail ? `<span class="d">${detail}</span>` : ''}</div>`;
    const mach = (name, rows, off) => `<div class="mach ${off ? 'off' : ''}">${ic('chevD', 'chev')}<span class="dot"></span>${name}${off ? '<span class="note">Reconnecting…</span>' : ''}</div>${rows.map(row).join('')}`;
    return `<div class="lights"><i></i><i></i><i></i></div>
      <div class="side-h">Agents ${ic('plus')}</div>
      <div class="search">${ic('search')}Search agents</div>
      <div class="inbox-entry">${ic('tray')}Inbox <span class="badge">2</span></div>
      <div class="side-sep"></div>
      ${mach('This Mac', [['ok', 'checkc', 'edc-blog', '1h', 'Draft saved to drafts/2026-11-leo.md'], ['', 'moon', 'autopilot-scratch', '2m']])}
      ${mach('Dionysus', [['run', 'sparkle', 'leo-app', dionysusOff ? '4m' : 'now', dionysusOff ? 'Last seen 4m ago' : 'Editing LeoEditorTabs.swift'], ['ny', 'qbubble', 'olympus', '12m', 'Asks: What cap for the Plex cache?'], ['ok', 'checkc', 'assistant', '41m']], dionysusOff)}
      ${mach('Hestia', [['ny', 'hand', 'brooklyn-cam', '27m', 'Permission: Bash']])}
      <div class="side-foot">${ic('terminal')}${ic('reload')}</div>`;
  };

  const toolbar = ({ title = 'leo-app', sub = '~/src/leo-app · claude · Dionysus', status = { b: 'Working', t: 'Editing LeoEditorTabs.swift' },
    changes = [142, 37], changesOn = false, changesDim = false, files = true, pane = true, view = 'terminal', paneIcon = 'dock', lights = false } = {}) => `
    ${lights ? `<div class="lights tbl"><i></i><i></i><i></i></div><span class="tg sbt">${ic('sidebar')}</span>` : ''}
    <div class="tb-title"><span class="tmenu"><b>${title}</b>${ic('chevD')}</span><span>${sub}</span></div>
    <span class="grow"></span>
    <span class="cap glass ${status.off ? 'off' : ''}"><span class="spin"></span><b>${status.b}</b>${status.t}</span>
    <span class="grow"></span>
    <span class="pill glass ${changesOn ? 'on' : ''} ${changesDim ? 'dim' : ''}">${ic('plusminus')}Changes ${changes ? `<span class="add">+${changes[0]}</span><span class="del">−${changes[1]}</span>` : '<span class="spin" style="width:11px;height:11px;border-radius:50%;border:2px solid var(--accent-soft);border-top-color:var(--accent)"></span>'}</span>
    <span class="tgrp glass"><span class="tg ${files ? 'on' : ''}">${ic('folder')}</span><span class="tg">${ic('globe')}</span><span class="tg ${pane ? 'on' : ''}">${ic(paneIcon)}</span></span>
    <span class="seg glass view"><span class="${view === 'terminal' ? 'on' : ''}">${ic('terminal')}Terminal</span><span class="${view === 'chat' ? 'on' : ''}">${ic('bubble')}Chat</span></span>
    <span class="tgrp glass"><span class="tg">${ic('stop')}</span><span class="tg">${ic('ellipsis')}</span></span>`;

  const navbar = (on) => `<div class="nav-bar">
    <span class="nb ${on === 'files' ? 'on' : ''}" title="Files">${ic('folder')}</span>
    <span class="nb ${on === 'changes' ? 'on' : ''}" title="Changes">${ic('plusminus')}<span class="badge sm gray">6</span></span>
    <span class="nb ${on === 'search' ? 'on' : ''}" title="Search">${ic('search')}</span>
    <span class="nb ${on === 'outline' ? 'on' : ''}" title="Outline">${ic('outline')}</span></div>`;

  // Tree row: [depth, kind (d|f|md), name, flags] where flags: open, closed, M/A/D/U, dot, sel, selq.
  const tree = (rows) => `<div class="tree">${rows.map(([d, kind, name, flags = '']) => {
    const f = flags.split(' ');
    const st = ['M', 'A', 'D', 'U'].find((s) => f.includes(s));
    const chev = kind === 'd' ? ic('chevD', `ch ${f.includes('closed') ? 'r' : ''}`) : '<span class="sp"></span>';
    const icon = kind === 'd' ? ic('folderf', 'fo') : kind === 'md' ? ic('filedoc', 'md') : ic('swiftf', 'sw');
    return `<div class="tr ${st || ''} ${f.includes('sel') ? 'sel' : ''} ${f.includes('selq') ? 'selq' : ''}" style="padding-left:${4 + d * 14}px">${chev}${icon}<span class="nm">${name}</span>` +
      `${f.includes('dot') ? '<span class="dot"></span>' : ''}${st ? `<span class="st">${st === 'U' ? '?' : st}</span>` : ''}</div>`;
  }).join('')}</div>`;

  const FILE_TREE = (sel = 'LeoEditorTabs.swift') => tree([
    [0, 'd', 'macos', 'open dot'],
    [1, 'd', 'Sources/Features/Leo', 'open dot'],
    [2, 'd', 'AgentPane', 'closed'],
    [2, 'd', 'Browser', 'closed'],
    [2, 'd', 'Editor', 'open dot'],
    [3, 'd', 'Markdown', 'closed'],
    [3, 'd', 'Syntax', 'closed'],
    [3, 'd', 'UI', 'closed dot'],
    [3, 'f', 'LeoClosedTabStack.swift', 'A'],
    [3, 'f', 'LeoEditorDocument.swift'],
    [3, 'f', 'LeoEditorLanguage.swift'],
    [3, 'f', 'LeoEditorLegacyTabCache.swift', 'D'],
    [3, 'f', 'LeoEditorTabs.swift', `M ${sel === 'LeoEditorTabs.swift' ? 'sel' : ''}`],
    [3, 'f', 'LeoReadDeadline.swift'],
    [3, 'f', 'LeoRowPanes.swift'],
    [2, 'd', 'Toolbar', 'closed'],
    [2, 'f', 'LeoMenuCommands.swift', 'M'],
    [1, 'd', 'Tests/LeoTests', 'open dot'],
    [2, 'f', 'LeoEditorTabsTests.swift', 'M'],
    [2, 'f', 'LeoRowPanesTests.swift'],
    [0, 'd', 'Packages', 'closed'],
    [0, 'd', 'docs', 'closed'],
    [0, 'md', 'scratch-notes.md', 'U'],
    [0, 'd', 'src', 'closed'],
    [0, 'md', 'README.md'],
  ]);

  const tabs = (items, tail = true) => `<div class="tabs">${items.map((t) => {
    if (t.pin) return `<div class="tab pin ${t.on ? 'on' : ''}">${ic(t.pin)}${t.t}${t.n ? `<span class="n">${t.n}</span>` : ''}</div>`;
    const end = t.dirty ? '<span class="dirty"></span>' : `<span class="x">${t.on ? ic('xmark') : ''}</span>`;
    return `<div class="tab ${t.on ? 'on' : ''} ${t.prev ? 'prev' : ''}">${t.warn ? ic('warnf', 'warn') : ic(t.ic || 'swiftf', t.ic ? '' : 'sw')}<span class="tl">${t.t}</span>${end}</div>`;
  }).join('')}${tail ? `<span class="tail">${ic('splitv')}${ic('ellipsis')}</span>` : ''}</div>`;

  const crumbs = (parts, right = '') => `<div class="crumbs">${parts.map((p, i) => {
    const o = typeof p === 'string' ? { t: p } : p;
    const lead = o.kind ? `<span class="kind ${o.kind}">${o.kind}</span>` : o.ic ? ic(o.ic, o.cls || '') : '';
    return `${i ? ic('chevR', 'sep') : ''}<span class="c ${o.on ? 'on' : ''}">${lead}${o.t}</span>`;
  }).join('')}<span class="r">${right}</span></div>`;

  const EDITOR_CRUMBS = (sym = 'reopenClosedTab()', on = false) => crumbs([
    { t: 'leo-app', ic: 'folder' }, 'macos', 'Sources', 'Features', 'Leo', 'Editor',
    { t: 'LeoEditorTabs.swift', ic: 'swiftf', cls: 'sw' }, { t: 'LeoEditorTabs', kind: 'C' }, { t: sym, kind: 'M', on },
  ]);

  const status = (items) => `<div class="status">${items.map((s) => (s === '|' ? '<span class="grow"></span>' : `<span class="i">${s}</span>`)).join('')}</div>`;
  const STATUS = (extra = '') => status([
    `${ic('branch')}feat/reopen-tab`, `${ic('server')}Dionysus · SFTP`, extra, '|', 'Ln 44, Col 9', 'Spaces: 4', 'UTF-8', 'LF', 'Swift',
  ].filter(Boolean));

  // The agent's Claude Code terminal (dock or side column).
  const TERM = () => `<div class="term"><div class="tin"><span class="dim">› Why does closing the last tab select nothing?</span>

<span class="gr">⏺</span> <b>Read</b>(macos/Sources/Features/Leo/Editor/LeoEditorTabs.swift)
  <span class="dim">⎿</span>  Read 61 lines
<span class="gr">⏺</span> <code>close(_:)</code> cleared the selection before the index clamp. Fixed and
  covered by <span class="bl">testClosingLastTabSelectsPrevious</span>.

<span class="gr">⏺</span> <b>Write</b>(macos/Sources/Features/Leo/Editor/LeoClosedTabStack.swift)
  <span class="dim">⎿</span>  Wrote <span class="gr">46 lines</span> to LeoClosedTabStack.swift
<span class="gr">⏺</span> <b>Update</b>(macos/Sources/Features/Leo/LeoMenuCommands.swift)
  <span class="dim">⎿</span>  Added File ▸ Reopen Closed Tab (⇧⌘T)

<span class="dim">› Add reopen-closed-tab (⇧⌘T) to the editor. Keep the last 20, restore at the old index.</span>

<span class="gr">⏺</span> I'll replace the legacy tab cache with a bounded stack and wire ⇧⌘T.

<span class="gr">⏺</span> <b>Update</b>(macos/Sources/Features/Leo/Editor/LeoEditorTabs.swift)
  <span class="dim">⎿</span>  Updated LeoEditorTabs.swift with <span class="gr">16 additions</span> and <span class="rd">4 removals</span>
<span class="gutter-del">     34 <span class="rd">-        tabs.remove(at: index)</span></span><span class="gutter-del">     35 <span class="rd">-        cache.forget(id)</span></span><span class="gutter-add">     35 <span class="gr">+        let tab = tabs.remove(at: index)</span></span><span class="gutter-add">     36 <span class="gr">+        closed.push(tab, index: index)</span></span>
<span class="gr">⏺</span> <b>Bash</b>(swift test --filter LeoEditorTabsTests)
  <span class="dim">⎿</span>  Running…

<span class="or">✻</span> <span class="or">Running tests…</span> <span class="dim">(38s · ↓ 2.1k tokens · esc to interrupt)</span>
<div class="box"><span class="dim">›</span> <span class="dim">Ask leo-app anything, or / for commands</span></div><span class="dim">  ⏵⏵ accept edits on · 2 background tasks</span></div></div>`;

  const dockTabs = (on = 'agent', collapsed = false, note = 'Running tests…') => `<div class="dtabs">
    <span class="dtab ${on === 'agent' ? 'on' : ''}">${ic('sparkle')}Agent<span class="dot"></span></span>
    <span class="dtab ${on === 'terminal' ? 'on' : ''}">${ic('terminal')}Terminal</span>
    <span class="dtab ${on === 'status' ? 'on' : ''}">${ic('pulse')}Status</span>
    <span class="r">${collapsed ? `<span style="font-size:11px">${note}</span>` + ic('chevU') : ic('chevD')}</span></div>`;

  // Canonical file: LeoEditorTabs.swift after the agent's change.
  const SRC = [
    'import AppKit',
    'import LeoKit',
    '',
    '/// One row\'s open files, in tab order, plus the tabs closed since the',
    '/// row was shown, so Reopen Closed Tab (⇧⌘T) can bring them back.',
    '@MainActor final class LeoEditorTabs: ObservableObject {',
    '    @Published private(set) var tabs: [LeoEditorTab] = []',
    '    @Published private(set) var selectedID: LeoEditorTab.ID?',
    '    private var closed = LeoClosedTabStack(limit: 20)',
    '    private let documents: LeoEditorDocumentStore',
    '',
    '    init(documents: LeoEditorDocumentStore) {',
    '        self.documents = documents',
    '    }',
    '',
    '    /// Opens `file`, or selects its tab when it is already open.',
    '    func open(_ file: LeoFileID, at position: LeoTextPosition? = nil) {',
    '        if let existing = tabs.first(where: { $0.file == file }) {',
    '            select(existing.id)',
    '            return',
    '        }',
    '        let tab = LeoEditorTab(file: file, position: position)',
    '        tabs.insert(tab, at: insertionIndex)',
    '        select(tab.id)',
    '    }',
    '',
    '    func select(_ id: LeoEditorTab.ID) {',
    '        selectedID = id',
    '        documents.prefetch(neighborsOf: id, in: tabs)',
    '    }',
    '',
    '    /// Closes a tab and remembers it for Reopen Closed Tab.',
    '    func close(_ id: LeoEditorTab.ID) {',
    '        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }',
    '        let tab = tabs.remove(at: index)',
    '        closed.push(tab, index: index)',
    '        if selectedID == id {',
    '            selectedID = tabs[safe: min(index, tabs.count - 1)]?.id',
    '        }',
    '    }',
    '',
    '    /// Reopens the most recently closed tab at its old index.',
    '    func reopenClosedTab() -> Bool {',
    '        guard let (tab, index) = closed.pop() else { return false }',
    '        tabs.insert(tab, at: min(index, tabs.count))',
    '        select(tab.id)',
    '        return true',
    '    }',
    '',
    '    private var insertionIndex: Int {',
    '        guard let selectedID, let i = tabs.firstIndex(where: { $0.id == selectedID }) else {',
    '            return tabs.endIndex',
    '        }',
    '        return i + 1',
    '    }',
    '}',
  ];
  // 1-based slice helper: lines a..b as {t, n} objects (merge overrides by line number).
  const slice = (a, b, over = {}) => SRC.slice(a - 1, b).map((t, i) => ({ t, n: a + i, ...(over[a + i] || {}) }));

  window.IDE = { esc, ic, hl, code, split, inline, hunk, sidebar, toolbar, navbar, tree, FILE_TREE, tabs, crumbs, EDITOR_CRUMBS, status, STATUS, TERM, dockTabs, SRC, slice };
})();
