// Leo main window backdrop for the What's New sheet. Fills #backdrop before
// icons.js runs, so its icons render too.
(() => {
  const agent = (icon, name, time, sel) =>
    '<div class="arow' + (sel ? ' sel' : '') + '"><i class="ic" data-i="' + icon + '"></i><span>' + name +
    '</span><span class="t">' + time + '</span></div>';
  const TERM = [
    '✻ Reading macos/Sources/Features/Leo/Settings/LeoGeneralSettingsView.swift',
    '✻ Reading docs/specs/2026-12-14-notifications-settings-whats-new.md',
    '',
    '⏺ Bash(zig build -Demit-macos-app=false)',
    '  ⎿  Build Summary: 214/214 steps succeeded',
    '',
    '⏺ Update(macos/Sources/Features/Leo/Settings/Sidebar/LeoSettingsSidebarItem.swift)',
    '  ⎿  Updated with 6 additions and 1 removal',
    '',
    '⏺ Running targeted tests: LeoPresenceStatusTests',
    '  ⎿  ✔ 9 tests passed',
    '',
    '> ',
  ].join('\n');
  document.getElementById('backdrop').innerHTML =
    '<aside class="lside">' +
      '<div class="lights"><i></i><i></i><i></i></div>' +
      '<div class="lside-h">Agents<i class="ic" data-i="plus"></i></div>' +
      '<div class="search"><i class="ic" data-i="search"></i>Search agents</div>' +
      '<div class="arow" style="margin-top:10px;padding-left:6px;font-weight:600"><i class="ic" data-i="inbox" style="color:var(--accent)"></i><span>Inbox</span><span class="t"></span></div>' +
      '<div class="mach"><i class="ic chev" data-i="chevD" data-w="2"></i><span class="dot"></span>Dionysus</div>' +
      agent('terminal', 'leoterm', '2m', true) + agent('terminal', 'olympus', '12m') +
      agent('terminal', 'assistant', '41m') + agent('moon', 'autopilot-scratch', '1h') +
      '<div class="mach"><i class="ic chev" data-i="chevD" data-w="2"></i><span class="dot"></span>Laptop</div>' +
      agent('terminal', 'edc-blog', '1h') + agent('moon', 'brooklyn-cam', '3h') +
    '</aside>' +
    '<section class="lmain"><div class="ltb">leoterm <small>Dionysus · Claude</small></div>' +
      '<div class="term">' + TERM + '</div></section>' +
    '<div class="scrim"></div>';
})();
