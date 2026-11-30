# Plan — README + leo.blackpaw.studio revamp

Spec (source of truth, incl. addendum): `docs/specs/2026-11-30-readme-website-revamp.md` · 2026-11-30
Platform call: Mac-first; iOS teaser only; no app code changes.
Repos: `LT` = `/Users/evan/.leo/agents/leoterm`, `WS` = `/Users/evan/.leo/agents/leo-website`.

## Discovery that shapes the plan
- Site is **dark-only** (`src/styles/global.css` `color-scheme: dark`). Decision: site uses dark shots only; README uses light+dark.
- No image pipeline: Astro 4.16.19, no `astro:assets`/sharp. Lighthouse budget ≥0.95 all categories (`lighthouserc.cjs`). Use `<Picture>` (AVIF+WebP) from `src/assets/shots/`.
- Tests: `WS/tests/landing.spec.ts` asserts 6 feature cards, 4 install options, demo terminal, channels heading, footer, 0 critical axe. Playwright `^1.59` → run locally under `heavy` (not Apollo).
- `og.png` from `WS/scripts/generate-og.mjs` (Playwright, manual). Installer at `WS/public/install`.
- leoterm: `MACOSX_DEPLOYMENT_TARGET = 13.0` (`macos/Ghostty.xcodeproj/project.pbxproj:775`); `leo-release.yml` publishes `Leo.dmg` on `leo-v*`; icon `macos/Assets.xcassets/AppIconImage.imageset/macOS-AppIcon-1024px.png`; SwiftUI claim `README.md:132`; Debug bundle id hardcoded (`pbxproj:1185`) → demo build overrides `PRODUCT_BUNDLE_IDENTIFIER=`.

## Shot manifest (fixed up front; C/D use placeholders at these names)
`<name>-light.png` / `<name>-dark.png`, native Retina, 1440×900 pt window (iOS: 1 device size).

| name | content | used by |
|---|---|---|
| mac-hero | sidebar + terminal + brief | site hero, README hero, og.png |
| mac-inbox | needs-you inbox w/ question + permission ask | band 1, README |
| mac-brief | agent brief | band 2 |
| mac-panes | terminal + browser pane + drawer | band 3 |
| mac-machines | sidebar with agents on 2 hosts | band 4 |
| mac-progress-usage | progress indicators + usage plugin | band 5 |
| mac-plugins | Settings → Plugins | band 6 |
| ios-inbox, ios-chat | iPhone sim, 9:41 status bar | iOS teaser |

Locations: `LT/docs/images/readme/` (compressed) and `WS/src/assets/shots/` (dark only).

## Order
A → { B ∥ C ∥ D } → G1 (shots) → swap real shots into C, D → G2 (preview) → G3 (ship).

## A — Verify facts (explore, low; read-only)
1. `gh api repos/blackpaw-studio/leoterm --jq .private` → `false`.
2. `curl -sIL https://github.com/blackpaw-studio/leoterm/releases/latest/download/Leo.dmg` → final 200; `gh release view -R blackpaw-studio/leoterm --json tagName` is a `leo-v*` tag.
3. Min macOS + archs from the shipped DMG (`LSMinimumSystemVersion`, `lipo -archs`); shipped plist wins over pbxproj.
4. `brew info blackpaw-studio/tap/leo` → formula vs cask, exact command.
5. Installer drift: diff leo repo `install.sh` vs `WS/public/install`.
6. Demo feasibility for B: does the bundled daemon auto-start / read prod config on demo-app launch; where briefs come from (seedable?); can usage plugin show fixture data without creds; how iOS connects to a daemon (direct vs relay).
Done: ≤15-line facts table with sources, appended to the spec.

## B — Demo fleet + captures (implement, high; Mac GUI)
B1. `LT/scripts/marketing/seed-demo-fleet.sh` (+ `README.md`): isolated-daemon recipe (short scratch path, `leo -c`, scratch cwd, `TMUX_TMPDIR`, short socket, web port before spawn); `up`/`down` (`down` uses `tmux -S <path> kill-server` only); 5–6 stub-claude agents with invented names/projects; seeded inbox (1 question, 1 permission ask), progress, briefs, usage fixtures (per A6); second isolated daemon as fake machine `build-box`; light/dark Ghostty theme pair. Check: `up` idempotent, `agent list` demo-only, `down` leaves no processes.
B2. Demo app build: `heavy xcodebuild -configuration Release PRODUCT_BUNDLE_IDENTIFIER=studio.blackpaw.leo.macos.demo …` (background; Debug only if Release signing blocks). Point at scratch socket via that defaults domain. Check: screenshot before any input shows demo agents only.
B3. Mac capture: Peekaboo `--capture-engine cg`, fixed 1440×900 pt; dark via `-AppleInterfaceStyle Dark` launch arg, light without; screenshot + confirm focus before every input, demo app only, no blind Return; hide cursor, no notifications.
B4. iOS: `simctl status_bar … --time 9:41`, `simctl ui booted appearance`, `simctl io booted screenshot`; connect to demo daemon per A6. No safe path → stop and report.
B5. `scripts/marketing/audit-shots.sh`: Vision OCR over every PNG vs deny-list (prod agent names, host names, "evan", emails, debug bundle id); assert 2× pixel size. Manual checklist per image at full size (no debug chrome, no overlap/clipping, light/dark parity, clean status bar, no cursor). Compress README copies (oxipng/pngquant; offer install if missing), ≤600 KB, ≤2400 px wide.
Done: 18 PNGs, audit exits 0, checklist path returned; commit on `LT` branch `docs/readme-revamp`, report hash.

**G1 (orchestrator):** contact sheet + full-size files via `leo_chat_post`; approval/redo via `leo_chat_ask` (no timeout).

## C — Site restructure (implement, medium; cwd WS, branch `feat/app-first`)
C1. Failing e2e first in `tests/landing.spec.ts`: hero (H1 "leo", new tagline, Download `href` = `…/leoterm/releases/latest/download/Leo.dmg`, requirements line per A3, headless link → `#install`); 6 `[data-feature-band]` each with `<img>` (alt, width, height); harness strip with 5 names; Under the hood with 6 `[data-feature-card]`; channels heading; iOS teaser contains "TestFlight", no `apps.apple.com`; install: Mac app before CLI, CLI has curl/brew(A4 form)/go/manual; footer "Built on Ghostty"; CLI links → `blackpaw-studio/leo`, app links → `blackpaw-studio/leoterm`; axe 0 critical. Watch them fail.
C2. Components: rewrite `Hero.astro`; new `FeatureBand.astro`, `FeatureBands.astro`, `Harnesses.astro`, `IosTeaser.astro`; `Features.astro` → "Under the hood" (keeps `DemoTerminal`); shorten `Channels.astro`; update `Install.astro`, `data/install.ts`, `Footer.astro`; reorder `pages/index.astro`. Copy in `data/*.ts`.
C3. Images: add `sharp`; `<Picture formats={['avif','webp']}>` with `widths`/`sizes`; hero eager + `fetchpriority="high"`, rest lazy. Dark shots only.
C4. `generate-og.mjs` composes wordmark + `mac-hero-dark` → `public/og.png` 1200×630; re-sync `public/install` (A5).
C5. Verify: `npx astro check`; `npm run build`; `heavy npx playwright test` (bg; desktop + mobile); `heavy npm run test:lh` (all ≥0.95, never lower the budget); no horizontal scroll at 390 px. Commit, report hash.

**G2 (orchestrator):** `playwright-cli` full-page screenshots of `npm run preview` at 1440 and mobile; inspect; post; approve.

## D — README rewrite (implement, low; LT branch `docs/readme-revamp`)
D1. Replace `README.md`: icon + name, pitch, hero `<picture>` (light/dark), features mirroring 6 bands, Download (DMG URL, requirements per A3, Sparkle auto-updates), Leo and the daemon (bundled; links to leo repo + docs), iOS (TestFlight, no store link), Built on Ghostty (fork, credit, MIT, upstream link), Building from source (→ `LEO.md`). Drop upstream roadmap/downloads/crash-report. Any UI-framework mention says AppKit.
D2. After G1: push branch (not main), screenshot the GitHub blob page in light + dark via `playwright-cli`, audit images/layout; link check (`lychee` or curl loop).

## G3 — Ship (orchestrator only; Evan approves exact commands)
`git -C WS push origin <sha>:main` (triggers `deploy.yml`); `git -C LT push origin <sha>:main` after rebase. Then `gh run watch` deploy + ci; `curl -sI https://leo.blackpaw.studio/` and `/install`; live-site screenshot inspected; README on main rechecked in both themes.

## Risks
- Prod leakage via bundled daemon/config → A6 + B2 guard; B stops before input if non-demo agents appear.
- Machines shot may need SSH → if unsafe, B reports instead of using a real host.
- Usage plugin may need real creds → band 5 falls back to progress-only shot, flagged.
- iOS may need relay/account → stop and ask.
- Lighthouse perf with imagery → AVIF, eager hero only; never lower the budget.
- Dispatch confinement for cwd WS → quote the error; run C from a leo-website agent instead.
- Repo weight → compressed copies only in LT; masters stay in scratch.
