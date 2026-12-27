// Shared pieces for the annotation mockups: icons, the sample screenshots, the
// marks, and small Mac / iPhone building blocks. Every function returns HTML.
const S = {
  select: '<path d="M4 2.2v10.6l2.9-2.6 1.8 4 1.8-.8-1.8-3.9h3.8z"/>',
  pen: '<path d="M2.5 13.5l.8-3.2 7.6-7.6a1.35 1.35 0 0 1 1.9 0l.5.5a1.35 1.35 0 0 1 0 1.9l-7.6 7.6zM9.6 4l2.4 2.4"/>',
  arrow: '<path d="M3 13L13 3M6.5 3H13v6.5"/>',
  box: '<rect x="2.2" y="3.2" width="11.6" height="9.6" rx="1.2"/>',
  text: '<path d="M3 5V3h10v2M8 3v10.2M6 13.2h4"/>',
  undo: '<path d="M5.6 2.8L2.6 5.8l3 3M2.8 5.8h6.4a3.9 3.9 0 0 1 0 7.8H6"/>',
  redo: '<path d="M10.4 2.8l3 3-3 3M13.2 5.8H6.8a3.9 3.9 0 0 0 0 7.8H10"/>',
  trash: '<path d="M2.6 4.2h10.8M6 4V2.4h4V4M4 4.4l.6 9.2h6.8l.6-9.2M6.7 7v4M9.3 7v4"/>',
  x: '<path d="M3.5 3.5l9 9M12.5 3.5l-9 9"/>',
  xfill: '<circle cx="8" cy="8" r="6.6" fill="currentColor" stroke="none"/><path d="M5.8 5.8l4.4 4.4M10.2 5.8l-4.4 4.4" stroke="var(--xk,#fff)"/>',
  clip: '<path d="M12.8 7.6l-5 5a3 3 0 0 1-4.3-4.3l5.6-5.6a2 2 0 0 1 2.9 2.9l-5.5 5.5a1 1 0 0 1-1.5-1.5l4.7-4.7"/>',
  mic: '<rect x="5.8" y="1.8" width="4.4" height="7.6" rx="2.2"/><path d="M3.4 7.6a4.6 4.6 0 0 0 9.2 0M8 12.2v2.2"/>',
  up: '<circle cx="8" cy="8" r="7" fill="currentColor" stroke="none"/><path d="M8 11.4V4.8M5.2 7.4L8 4.6l2.8 2.8" stroke="#fff"/>',
  plus: '<circle cx="8" cy="8" r="7" fill="currentColor" stroke="none"/><path d="M8 4.8v6.4M4.8 8h6.4" stroke="var(--xk,#fff)"/>',
  doc: '<path d="M4 1.8h5l3 3v9.4H4zM9 1.8v3h3"/>',
  warn: '<path d="M8 2l6.3 11.2H1.7zM8 6.4v3M8 11.3h.01"/>',
  chev: '<path d="M10 3L5 8l5 5"/>', down: '<path d="M4 6.2l4 4 4-4"/>',
  shift: '<path d="M8 2.5L2.8 8h2.7v5h5V8h2.7z"/>', del: '<path d="M5.4 3.5h8.2v9H5.4L1.8 8zM7.8 6.2l3.4 3.6M11.2 6.2L7.8 9.8"/>',
}
const ic = (n, w = 1.5) => `<i class="ic"><svg viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round">${S[n]}</svg></i>`
const COLORS = ['#ff3b30', '#ffcc00', '#34c759', '#0a7aff', '#000000', '#ffffff']
const TOOLS = ['select', 'pen', 'arrow', 'box', 'text']

// ---- Marks. Coordinates are in the sample image's own pixels. ----
const box = (x, y, w, h, c, s) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" fill="none" stroke="${c}" stroke-width="${s}" stroke-linejoin="round"/>`
const arrow = (x1, y1, x2, y2, c, s) => {
  const a = Math.atan2(y2 - y1, x2 - x1), h = s * 4.2
  const p = (d) => `${x2 - h * Math.cos(a + d)},${y2 - h * Math.sin(a + d)}`
  return `<path d="M${x1},${y1}L${x2},${y2}M${p(.55)}L${x2},${y2}L${p(-.55)}" fill="none" stroke="${c}" stroke-width="${s}" stroke-linecap="round" stroke-linejoin="round"/>`
}
const pen = (d, c, s) => `<path d="${d}" fill="none" stroke="${c}" stroke-width="${s}" stroke-linecap="round" stroke-linejoin="round"/>`
const text = (x, y, t, c, z) => `<text x="${x}" y="${y}" font-family="-apple-system, sans-serif" font-weight="700" font-size="${z}" fill="${c}" stroke="#fff" stroke-width="${z * .2}" stroke-linejoin="round" paint-order="stroke">${t}</text>`
const dashed = (x, y, w, h, s) => `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${s * 2}" fill="none" stroke="#fff" stroke-width="${s * 2.2}"/><rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${s * 2}" fill="none" stroke="#0a6fe8" stroke-width="${s}" stroke-dasharray="${s * 4} ${s * 3}"/>`

const RED = COLORS[0], BLUE = COLORS[3]
const WEB_MARKS = box(862, 112, 316, 146, RED, 9) + text(944, 322, 'Cut off', RED, 46) + arrow(742, 226, 888, 100, RED, 10)
  + pen('M668,490 C652,452 716,442 760,446 C810,450 832,470 820,496 C806,524 730,530 694,516 C664,506 654,482 690,460', BLUE, 9)
const APP_MARKS = box(12, 744, 366, 82, RED, 5) + arrow(120, 640, 170, 730, RED, 6) + text(36, 626, 'Too low', RED, 28)
  + pen('M288,322 C284,300 314,293 344,296 C376,300 386,318 376,334 C362,350 308,350 292,338 C282,330 284,310 304,300', BLUE, 5)

// ---- Sample screenshots: an invented delivery company, web and phone. ----
const at = (x, y, css, t = '') => `<div style="left:${x}px;top:${y}px;${css}">${t}</div>`
function webPage() {
  const nav = ['Overview', 'Deliveries', 'Drivers', 'Stock', 'Reports'].map((n, i) =>
    at(16, 112 + i * 50, `width:158px;height:42px;line-height:42px;padding-left:14px;border-radius:8px;${i === 1 ? 'background:var(--g);color:#fff;font-weight:600' : 'color:var(--i2)'}`, n)).join('')
  const card = (x, l, v, c = '') => at(x, 124, 'width:292px;height:122px;border:1.5px solid var(--l);border-radius:12px;overflow:hidden',
    at(20, 18, 'color:var(--i2);font-size:19px', l) + at(20, 48, `font-size:46px;font-weight:700;${c}`, v))
  const rows = [['4417', 'Elm Street', 'On time', '9:40'], ['4418', 'Harbor Road', 'On time', '10:05'], ['4419', 'Mill Lane', 'Late', '10:20'], ['4420', 'Station Road', 'On time', '10:45'], ['4421', 'Park View', 'On time', '11:10'], ['4422', 'Hill Top', 'Waiting', '11:30'], ['4423', 'Canal Walk', 'Waiting', '11:50']]
    .map((r, i) => { const y = 332 + i * 62
      return at(230, y, 'width:940px;height:1.5px;background:var(--l)') + [250, 400, 700, 1040].map((x, j) =>
        at(x, y + 19, j === 2 && r[2] === 'Late' ? 'color:#d63a2f;font-weight:600' : j ? '' : 'color:var(--i2)', r[j])).join('') }).join('')
  return at(0, 0, 'width:190px;height:800px;background:var(--p2)') + at(18, 34, 'font-size:26px;font-weight:700;color:var(--g)', 'Fernway') + nav
    + at(230, 38, 'font-size:36px;font-weight:700', 'Deliveries')
    + at(700, 38, 'width:270px;height:48px;line-height:46px;border:1.5px solid var(--l);border-radius:9px;padding-left:18px', 'Mon 4 to Sun 10 May')
    + at(904, 48, 'width:252px;height:48px;line-height:48px;border-radius:9px;background:var(--g);color:#fff;font-weight:600;text-align:center', 'New Delivery')
    + card(230, 'On time', '94%') + card(552, 'Late', '12') + card(874, 'Total this month', '$1,048,209.50', 'font-size:52px')
    + [250, 400, 700, 1040].map((x, i) => at(x, 292, 'color:var(--i2);font-size:18px;font-weight:600', ['Order', 'Stop', 'Status', 'Due'][i])).join('') + rows
}
function appPage() {
  const item = (y, n, d, p) => at(20, y, 'width:64px;height:64px;border-radius:12px;background:var(--p2)')
    + at(36, y + 16, 'width:32px;height:32px;border-radius:50%;background:var(--g);opacity:.55')
    + at(100, y + 10, 'font-size:17px;font-weight:600', n) + at(100, y + 34, 'font-size:15px;color:var(--i2)', d) + at(300, y + 20, 'font-size:17px;font-weight:600;width:66px;text-align:right', p)
  return at(24, 16, 'font-size:15px;font-weight:600', '9:41') + at(20, 58, 'font-size:32px;font-weight:700', 'Basket')
    + item(124, 'Oat crackers', '2 packs', '$6.40') + item(208, 'Green apples', '1 kg', '$3.90') + item(292, 'Rye bread', '1 loaf', '$41.50')
    + at(20, 388, 'width:350px;height:1px;background:var(--l)')
    + [['Subtotal', '$51.80'], ['Delivery', '$2.00'], ['Total', '$53.80']].map(([a, b], i) => at(20, 410 + i * 36, `font-size:17px;${i === 2 ? 'font-weight:700' : 'color:var(--i2)'}`, a) + at(270, 410 + i * 36, `width:96px;text-align:right;font-size:17px;${i === 2 ? 'font-weight:700' : ''}`, b)).join('')
    + at(20, 540, 'width:350px;height:56px;border-radius:12px;background:var(--p2)') + at(36, 558, 'font-size:17px', 'Leave by the side door')
    + at(20, 756, 'width:350px;height:58px;line-height:58px;border-radius:14px;background:var(--g);color:#fff;text-align:center;font-size:18px;font-weight:600', 'Place Order')
    + at(125, 832, 'width:140px;height:5px;border-radius:3px;background:var(--i)')
}
const frame = (iw, ih, page) => (w, { night = false, marks = '', style = '' } = {}) => {
  const k = w / iw
  return `<div class="shot" style="width:${w}px;height:${ih * k}px;${style}"><div class="page ${night ? 'night' : ''}" style="width:${iw}px;height:${ih}px;transform:scale(${k})">${page()}</div><svg viewBox="0 0 ${iw} ${ih}">${marks}</svg></div>`
}
const web = (w, o = {}) => frame(1200, 800, webPage)(w, { marks: WEB_MARKS, ...o })
const app = (w, o = {}) => frame(390, 844, appPage)(w, { marks: APP_MARKS, ...o })

// ---- Mac pieces ----
const btn = (t, c = '') => `<span class="btn ${c}">${t}</span>`
const ib = (n, c = '') => `<span class="ib ${c}">${ic(n)}</span>`
const tools = (sel) => TOOLS.map((t) => ib(t, t === sel ? 'sel' : '')).join('')
const seg = (sel) => `<span class="seg">${tools(sel)}</span>`
const swatch = (c, on) => `<span class="sw ${on ? 'sel' : ''}"><i style="background:${c}"></i></span>`
const swatches = (sel = 0) => COLORS.map((c, i) => swatch(c, i === sel)).join('')
const sp = '<span class="sp"></span>', vs = '<span class="vsep"></span>', hs = '<span class="hsep"></span>'
const field = (t = 'Caption (optional)', on = false) => `<span class="field ${on ? 'on' : ''}">${t}${on ? '<i class="caret"></i>' : ''}</span>`
const TERM = ['&gt; fix the header', '', 'Reading 4 files', 'Editing header.css', '', 'Build passed', '12 tests passed', '', 'Posted a', 'screenshot to chat', '', '&gt; '].join('\n')
const paneWindow = (inner, { h = 600, dark = false } = {}) =>
  `<div class="mac ${dark ? 'dark' : ''}" style="width:480px;height:${h}px"><div class="titlebar">fernway-web</div><div class="split"><div class="term">${TERM}</div><div class="pane">${inner}</div></div></div>`
const fullWindow = (inner, { w = 1000, h = 660, dark = false } = {}) =>
  `<div class="mac ${dark ? 'dark' : ''}" style="width:${w}px;height:${h}px"><div class="titlebar"><span class="lights"><i></i><i></i><i></i></span>fernway-web</div><div class="full">${inner}</div></div>`

// ---- iPhone pieces ----
const t44 = (n, c = '') => `<span class="t44 ${c}">${ic(n)}</span>`
const ptools = (sel) => TOOLS.map((t) => t44(t, t === sel ? 'sel' : '')).join('')
const pdot = (c, on = false) => `<span class="t44 ${on ? 'pick' : ''}"><i class="dot" style="background:${c}"></i></span>`
const pdots = (sel = 0) => COLORS.map((c, i) => pdot(c, i === sel)).join('')
const glass = (inner, c = '', style = '') => `<span class="g ${c}" style="${style}">${inner}</span>`
const pfield = (t = 'Caption (optional)', on = false) => `<span class="pf ${on ? 'on' : ''}">${t}${on ? '<i class="caret"></i>' : ''}</span>`
const stage = (top, bottom, inner, style = '') => `<div class="stage" style="top:${top}px;bottom:${bottom}px;${style}">${inner}</div>`
const phone = (cls, inner) => `<div class="phone ${cls}">${inner}</div>`
const keyboard = (words, go = 'return') => {
  const k = (s) => [...s].map((c) => `<span class="k">${c}</span>`).join('')
  return `<div class="kb"><div class="sug">${words.map((w) => `<span>${w}</span>`).join('')}</div>
  <div class="kr">${k('qwertyuiop')}</div><div class="kr">${k('asdfghjkl')}</div>
  <div class="kr"><span class="k f" style="width:43px">${ic('shift')}</span><span style="width:2px"></span>${k('zxcvbnm')}<span style="width:2px"></span><span class="k f" style="width:43px">${ic('del')}</span></div>
  <div class="kr"><span class="k f" style="width:88px">123</span><span class="k" style="width:181px;font-size:16px">space</span><span class="k f ${go === 'send' ? 'go' : ''}" style="width:88px">${go}</span></div></div>`
}
const tile = (title, sub, inner) => `<div><p class="cap">${title}</p><p class="sub">${sub}</p>${inner}</div>`
const row = (...x) => `<div class="row">${x.join('')}</div>`
const notes = (pairs) => `<div class="notes">${pairs.map(([h, ...p]) => `<h2>${h}</h2>${p.map((t) => `<p>${t}</p>`).join('')}`).join('')}</div>`
const board = (title, lede, ...rows) => { document.body.innerHTML = `<div class="board"><h1>${title}</h1><p class="lede">${lede}</p>${rows.join('')}</div>` }
