# Marketing screenshots

Everything needed to restage and recapture the README and website screenshots
of Leo.app (and the iOS teaser) from an isolated, fully fictional fleet. No
real agent, project, machine or account name should ever reach a shot.

| File | What it does |
|---|---|
| `seed-demo-fleet.sh` | `up` / `down` / `status` / `theme` / `app-env` for the demo fleet |
| `demo-fleet/` | the fleet's content: stub `claude`, canned terminal screens, briefs, DEBUG fixtures |
| `seed-chat-thread.sh` + `demo-fleet/chat/` | seeds `quill-web`'s Leo Chat thread (exchange, image, report file, open ask card) through the daemon's real chat routes |
| `virtual-hidpi-display.swift` | 2x HiDPI virtual display (private `CGVirtualDisplay`) for 2880x1800 captures on a 1x host |
| `demo-fleet/screens/real/` | terminal screens recorded from real Claude Code sessions (see below), replayed by the stub |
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

## Real Claude Code screens

The terminals in the hero, progress and panes shots show real Claude Code, not
a drawing of it. A real `claude` cannot log in under the demo HOME (its
credentials live in the user's keychain and config dir), so the screens are
recorded once and replayed:

1. Throwaway git repos named after the demo agents live under the real
   `~/Projects/` (`harbor-api`, `quill-web`, `orchard-ios`). The real HOME is
   needed for `claude`'s auth, and its banner shows the path lowercased
   (`~/projects/<name>`; the volume is case-insensitive).
   `demo-fleet/record/mkrepos.sh` recreates them, each a handful of fictional
   source files. It and `rec.py` only touch repos carrying the
   `.git/.leo-demo-repo` marker it writes, so a real project that shares a
   name is refused, never deleted or reset.
2. `demo-fleet/record/rec.py` drives steps 2-4 (tmux conf: `record/tmux.conf`;
   output dir `REC_OUT`, default `/tmp/leo-demo/rec-out`). By hand: run `claude --setting-sources project --settings '{"theme":"dark|light"}'
   --permission-mode default --model ... --effort ... --disable-slash-commands`
   in a private tmux (`tmux -S <path> -f <conf>`, status off, `focus-events on`,
   RGB) sized to the demo pane (`tmux -S <demo socket> list-panes` while the app
   shows the shot: 136x43 full width, 67x43 beside the browser pane). Scrub the
   environment of `LEO_*`, `CLAUDE_CODE_*` and other session variables but keep
   HOME and `CLAUDE_CONFIG_DIR`, or auth fails.
3. Stage a real task per agent and answer only the prompts it needs: harbor-api
   stops on a real Bash permission prompt (`npm run migrate -- --env staging`, a
   script that only prints), quill-web finishes with edits and a passing
   `npm test`, orchard-ios runs `./scripts/archive.sh` (prints build-like output,
   then sleeps) and is captured mid-run.
4. `tmux capture-pane -e -p` plus the cursor cell become
   `demo-fleet/screens/real/<agent>.<theme>.<cols>.snap` and `.cur`.
   `stub-claude.sh` replays the snapshot that matches the pane's width and the
   current theme (`$ROOT/theme`, written by `seed-demo-fleet.sh theme`) and
   redraws on resize. Agents without a snapshot keep the canned screen.
5. Before committing, read the `.snap` text for identity: the banner shows the
   Claude Code version, model, effort and the plan name ("Claude Team"), never an
   email or organization name. Keep the banner out of frame (a long session
   scrolls it away) and grep the snapshots for `@`, `/Users/` and the personal
   deny-list terms. Real Claude Code has no status line unless configured; none is.
6. Delete the throwaway repos and the session transcripts they created under the
   config dir's `projects/` afterwards.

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
- The display is whatever the host has. On a 1x host, build and run the helper
  for the capture only: `swiftc -O virtual-hidpi-display.swift -o /tmp/vhidpi`,
  then `/tmp/vhidpi 1440 940 &` (940 pt leaves room for the menu bar over a
  1440x900 window). Move only the demo window onto it, capture, then
  `kill -TERM` the helper and check `system_profiler SPDisplaysDataType`. While
  it runs, macOS may shrink the physical display's mode; it restores on exit.
  If the private API is missing on a new macOS the helper exits non-zero with
  the reason.
- Masters are 2880x1800 px. Peekaboo needs `see --retina --capture-engine cg`
  for native pixels. The committed copies are downscaled to 2400 px wide and
  pngquant-quantised (<= 600 KB each).
- Brief shot: use `LEO_ATTENTION_FIXTURE=/nonexistent`, restart the fleet
  (`down`, `up`, ~25 s) so the item is unseen daemon-side, and open the finished
  `dune-infra` item in the Inbox.
- Panes shot: Terminal and Chat are a segmented choice; make sure Chat is off.
  The browser pane is driven through the daemon's client-tools relay
  (`POST /api/agent/<name>/client-tools/call`, bearer = `state/agent.token`,
  `browser_navigate`) to the fake app on `127.0.0.1:18492`, served by
  `seed-demo-fleet.sh` from `demo-fleet/site/`.
- iOS: build with Xcode 26.5 for a dedicated simulator, with Xcode's ad-hoc
  signing (`CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY=-
  DEVELOPMENT_TEAM=`); an unsigned build fails pairing with "Keychain error: A
  required entitlement isn't present". Pair by pasting the demo daemon's
  `leo pair --json` `qr_payload` (loopback URL, no relay). Rename the payload's
  `name` first so the real host name does not show. Use
  `simctl status_bar override --time 9:41` and `simctl ui appearance`.

## Chat shot

`seed-demo-fleet.sh up`, then `seed-chat-thread.sh [agent]` (default `quill-web`;
needs the fleet freshly up, the thread is append-only). Launch the app, select
`quill-web`, turn Chat on, and capture at 1440x900 pt (`mac-chat-dark.png`).
Click the toolbar controls by exact label and role (`Chat` checkbox): a loose
match hit the sidebar's "New Terminal" and the drawer's "Terminal" button, which
open a plain shell showing the real host name. Do not drag the Terminal/Chat
divider: the app remembers it and the stub terminal wraps badly at other
widths. `demo-fleet/chat/quill-dark-mode.png` is the Quill page in dark mode at
a 900x550 viewport, 2x (playwright, `colorScheme: 'dark'`, page served on 18492).
The terminal pane next to Chat is 83x43, so the shot replays
`screens/real/quill-web.dark.83.snap`, recorded with
`REC_COLS=83 python3 demo-fleet/record/rec.py quill-web dark` (the stub only
replays a snapshot whose width matches the pane exactly; a new layout needs a
new recording).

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
