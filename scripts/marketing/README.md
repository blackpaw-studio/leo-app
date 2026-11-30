# Marketing screenshots

Everything needed to restage and recapture the README and website screenshots
of Leo.app (and the iOS teaser) from an isolated, fully fictional fleet. No
real agent, project, machine or account name should ever reach a shot.

| File | What it does |
|---|---|
| `seed-demo-fleet.sh` | `up` / `down` / `status` / `theme` / `app-env` for the demo fleet |
| `demo-fleet/` | the fleet's content: stub `claude`, canned terminal screens, briefs, DEBUG fixtures |
| `launch-demo-app.sh` | launch the demo Debug build (refuses any bundle id not ending `.demo`) in light or dark with the demo env |
| `audit-shots.sh` + `ocr.swift` + `audit-denylist.txt` + `audit-allowlist.txt` | pixel-size check and OCR deny-list scan over a directory of PNGs; the allowlist holds reviewed false positives |

## The fleet

`seed-demo-fleet.sh up` starts two real `leo service` daemons under
`DEMO_ROOT` (default `/tmp/leo-demo`; keep it short, unix sockets cap at 104
bytes):

- `main`, This Mac: `harbor-api`, `lighthouse-docs`, `orchard-ios`,
  `tidepool-ml`, `quill-web`, `dune-infra`
- `build-box`, a pretend second machine: `ci-runner`, `bench-suite`

Each daemon has its own scratch `HOME`, config, web port (18490, 18491),
private tmux server and a stub `claude` first on `PATH`. The stub paints a
canned session for its agent and posts that agent's brief through the daemon's
real `/api/agent/brief` route. `down` stops the daemons, kills each side's own
tmux server by explicit socket (`tmux -S <path> kill-server`, never bare) and
deletes the agent records, so the next `up` starts clean.

Safety rules, learned the hard way (see the isolated-daemon notes in the agent
memory): every daemon command runs under `env -i` with an explicit `HOME`,
`CFFIXED_USER_HOME` and `TMUX_TMPDIR`; the cwd is scratch so config
auto-detect cannot reach `~/.leo/leo.yaml`; and nothing here ever addresses the
production daemon or its tmux server.

## The demo app

The app side is a Debug build of Leo.app with its bundle id overridden, so it
gets its own defaults domain and single-instance lock:

```sh
cd macos
xcodebuild build -project Ghostty.xcodeproj -scheme Ghostty -configuration Debug \
  -derivedDataPath build/DD PRODUCT_BUNDLE_IDENTIFIER=studio.blackpaw.leo.macos.demo \
  CODE_SIGNING_ALLOWED=NO
```

Launch it with `launch-demo-app.sh <Leo.app> light|dark [KEY=VALUE...]`: it
writes the terminal palette (`seed-demo-fleet.sh theme`), puts
`AppleInterfaceStyle` and the Sparkle first-run keys in the demo defaults
domain (never pass `-AppleInterfaceStyle` as an app argument: Ghostty parses
arguments as config and shows a modal error), and opens the app with
`seed-demo-fleet.sh app-env` applied. The important variable is the DEBUG-only
`LEO_SOCKET_PATH`: it points the app at the demo daemon's socket and keeps the
app from registering or starting the bundled daemon. The same launch carries
the DEBUG fixtures that overlay attention, usage and progress
(`LEO_ATTENTION_FIXTURE`, `LEO_PROGRESS_FIXTURE`).

Gotchas:

- The demo prefs live in the real `~/Library/Preferences/studio.blackpaw.leo.macos.demo.plist`
  even with `CFFIXED_USER_HOME`; delete them afterwards with
  `defaults delete studio.blackpaw.leo.macos.demo`.
- The Debug build prints a "debug build" banner in the terminal when the Zig
  core is also Debug. Build the core `-Doptimize=ReleaseFast` (the Swift app
  stays Debug, so the DEBUG fixtures remain).
- `LEO_ATTENTION_FIXTURE` rebuilds the rows and drops agent briefs. Capture the
  brief shot with `LEO_ATTENTION_FIXTURE=/nonexistent` passed to the launcher.
- Terminal panes start under login(1), which resets `HOME`. `up` therefore
  installs `~/.local/bin/leo` in the demo home as a wrapper that pins the demo
  `HOME`, tmux dir and `-c` config, so an attach can never reach production.
- The display is whatever the host has. On a 1x display the Mac masters are
  1440x900 px; on a Retina display capture 2880x1800 and pass
  `--mac-size 2880x1800` (the default) to the audit.

## Capturing

Capture with Peekaboo through its bridge (`--capture-engine cg`) at a
1440x900 pt window (2880x1800 px on a Retina display). Attach a terminal with a
right-click on the agent's row, then the "Attach" menu item (an AX click on the
row only selects it); Settings opens with the `Leo > Settings…` menu item.
Before any click or
keystroke, take a screenshot and confirm the demo app is frontmost and its
sidebar lists only demo agents.

## Audit

```sh
scripts/marketing/audit-shots.sh <dir-of-pngs> [--mac-size 1440x900]
```

Fails on a wrong pixel size, or when OCR finds a deny-list term (bundle ids,
paths, the personal terms in the untracked `AUDIT_DENYLIST_EXTRA` file such as
the owner's name, email and real host names, and every name under
`~/.leo/agents/`). OCR text lands in `<dir>/ocr/` for review. Then open every
image at full size and check, per image: no debug-only chrome, nothing
overlapping or clipped, light and dark pairs match in content, no cursor, a
clean iOS status bar (9:41, full battery), no personal data.
