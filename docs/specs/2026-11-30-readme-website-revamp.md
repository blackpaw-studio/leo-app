# README + leo.blackpaw.studio revamp

Date: 2026-11-30 · Status: draft for approval
Repos: `leoterm` (README, screenshots), `leo-website` (`~/.leo/agents/leo-website`, Astro 4 → GitHub Pages)
Platform call: site and README are Mac-first; iOS appears only as a teaser (TestFlight, no store link).

## Goal

The Mac app is now the front door to Leo: it bundles the daemon. The README (still upstream Ghostty's) and the site (daemon CLI only, last touched 2026-07-14) both need to say so.

## Decisions (Evan, 2026-11-30)

- **App-first.** Leo.app is the hero and the primary download. The daemon/CLI is "under the hood" plus a headless/server install path.
- **README is public and user-facing.** It pitches Leo.app; contributor build docs come after.
- **iOS teaser only.** One section, 1–2 iPhone shots, labelled "TestFlight beta" with no store link.
- **Screenshots come from a staged demo fleet.** An isolated daemon and the debug app run fake agents. No real agent, project, machine or account names appear in any image.
- **Evolve the current look.** Keep the Astro stack, the `leo` wordmark and the terminal identity. Restructure the content; no rebrand.

## Website: one landing page, top to bottom

1. **Hero.** Wordmark, a new tagline centred on the app (e.g. "Mission control for your coding agents"), a **Download for Mac** button linking to the latest GitHub release `Leo.dmg`, a requirements line (min macOS, Apple silicon/Intel, verified from the app target), and a secondary link "Running headless? Install the CLI →" (anchor to Install). Large hero screenshot: sidebar, terminal and brief.
2. **Feature bands.** Alternating shot and copy, one shot each:
   - Needs-you inbox: every question and permission ask in one place.
   - Agent brief: "where was I" summaries per agent.
   - A real terminal (built on Ghostty) plus browser and drawer panes per agent.
   - Machines: agents on other hosts, one sidebar.
   - Live progress and usage: progress indicators and the usage plugin (Claude/Codex limits).
   - Plugins: GitHub, usage, install links.
3. **Harnesses strip.** claude, codex, opencode, pi, Antigravity.
4. **Under the hood.** The current six daemon cards, condensed: supervised agents, scheduled tasks, templates, attachable sessions, remote CLI, web dashboard. Keep the channels section (Telegram/Discord/iMessage), shortened.
5. **iOS teaser.** "Leo on your phone": inbox and chat shots, TestFlight label.
6. **Install.** Mac app first (DMG, Sparkle auto-update, daemon bundled), then the CLI (curl, Homebrew, `go install`, manual). Verify the Homebrew form against the tap (`--cask` or not).
7. **Footer.** Unchanged, plus a "Built on Ghostty" credit.

Also: regenerate `og.png` with a product shot, re-sync `public/install` from leo's current `install.sh`, and update the GitHub links so the app goes to `blackpaw-studio/leoterm` releases and the CLI to `blackpaw-studio/leo`. Existing CI (astro check, Playwright+axe, Lighthouse) must stay green. Images are served responsively (WebP/AVIF, sized) so Lighthouse scores don't regress.

## README (leoterm)

Replace the upstream Ghostty README with:
app icon and name, one-line pitch, hero screenshot, a short feature list (mirrors the site bands), Download (release DMG, requirements, auto-updates), "Leo and the daemon" (bundled; link to the leo repo and docs), iOS (TestFlight note), "Built on Ghostty" (fork relationship, credit, licence, link upstream), and "Building from source" (pointer to `LEO.md`). Remove the upstream roadmap, download links and crash-report sections. Fix the "SwiftUI" claim: Leo's Mac app is AppKit.

## Screenshots

- Staged with the isolated-daemon recipe (scratch config, `TMUX_TMPDIR`, separate debug bundle id) and stub-claude agents seeded with plausible demo names, briefs, inbox asks, progress and usage.
- Captured at native Retina in **light and dark**. The site uses `prefers-color-scheme` `<picture>` sources; the README uses GitHub's `#gh-dark-mode-only`/`<picture>`.
- Seeding lives in a committed script (`scripts/marketing/seed-demo-fleet.sh` or similar) plus a short README, so shots can be recaptured as the app changes.
- Every image is inspected at full size before use: no real names, no debug chrome, no overlaps.
- Stored at `leoterm/docs/images/readme/` and `leo-website/public/shots/`.

## Out of scope (follow-ups, not this work)

Homebrew cask for Leo.app; the docs site (`docs.leo.blackpaw.studio`); a demo video or animated captures; App Store or iOS marketing beyond the teaser; any app code changes.

## Done when

- The site is deployed to leo.blackpaw.studio with the structure above, and CI is green.
- The leoterm README on `main` is rendered on GitHub in light and dark and checked.
- Every shot is from the demo fleet and audited. Evan has seen the screenshot set and a preview of the site before deploy.

## Facts to verify during build

Min macOS for the Leo app target; the release asset name and URL (`releases/latest/download/Leo.dmg`); that `blackpaw-studio/leoterm` releases are public; the Homebrew tap command.

## Addendum (2026-11-30, plan review)

- The site is dark-only (`color-scheme: dark`), so it uses **dark shots only**; the README keeps light and dark `<picture>` pairs.
- Site shot sources live in `leo-website/src/assets/shots/` (processed by `astro:assets` into AVIF/WebP), not `public/shots/`.
- `DemoTerminal` stays, inside "Under the hood".
- **Demo isolation (Evan, 2026-11-30):** add a DEBUG-only `LEO_SOCKET_PATH` env override (the socket is hardcoded to `~/.leo/state/leo.sock`) that also skips bundled-daemon registration. This is the one allowed app code change, done test-first. Release builds are unaffected.
- **Band 5 is "Live progress" only (Evan, 2026-11-30):** the usage plugin has no fixture mode, so usage gets one line of copy and no shot. The manifest name becomes `mac-progress`.
- **Homebrew:** `brew install --cask blackpaw-studio/tap/leo` installs the CLI only, never the app.
