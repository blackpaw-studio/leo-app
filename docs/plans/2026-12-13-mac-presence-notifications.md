# Mac presence + in-app toasts: implementation plan

The spec is `docs/specs/2026-12-13-mac-presence-notifications.md` and wins on any conflict. Branch: `feat/mac-presence`.

**Platform: Mac only.** LeoKit holds the pure logic: presence evaluator, heartbeat reducer, presence requests, toast stack, alert router and chat alert filter. The Mac app holds the system sources (idle, lock, sleep), the controllers, the views and the wiring. iOS needs no change because its pushes simply stop arriving while the Mac holds presence. An iOS presence signal is out of scope; park it as an autopilot idea.

The daemon side (PUT/DELETE `/api/v1/presence` and the Notifier gate) is built separately by the `leo` agent. Every step here codes against fakes; only step 11 needs the real daemon.

## Orchestrator decisions (Evan can veto)

- **Transport.** The Mac reaches the local daemon and every remote Machine over a unix socket. Remote Machines go through the app's SSH tunnel (`LeoTunnelSocketTransport`). Presence reuses `LeoDaemonTransport.send`. HTTPS (`LeoWebDaemonClient`) is not involved. No auth header is needed because the socket is the trust boundary.
- **Time.** Reducers take a monotonic `now: TimeInterval` (uptime), like `LeoAttentionReducer.tick(now:)`. Controllers take injected `now` and `sleep`, like `LeoMachineRegistry`. Tests use no real sleeps.
- **Idle polling.** Idle time can't be observed, only polled. While the toggle is on and the screen is unlocked, re-evaluate at the earliest of three deadlines:
  - the next heartbeat due,
  - `120 − idle` seconds from now,
  - `idlePollInterval` (5 s) while idle.

  Lock, unlock, sleep, wake and toggle changes trigger an immediate evaluation.
- **Toggle changes.** They reach presence through an explicit callback from `LeoAttentionController.enable()`/`disable()`. There is no defaults KVO, per the quit-deadlock lesson: no `queue: .main` defaults observers.
- **Errored alerts.** The spec lists errored as an alert source, but `LeoAttentionNotification` drops it today (body `nil`). Add the body "Error" for both toast and banner.
- **Chat banners.** These are new: the Mac posts no chat banners today. With pushes held, a chat message arriving while Leo is in the background needs one.
- **Routing.** Routing happens at post time, and `willPresent` for Leo notifications returns `[]`. This closes the race where a banner is posted in the background but delivered after Leo became frontmost.
- **Frontmost but no visible Leo window** (all minimized, or only Settings open): route to a banner.
- **One toast per target.** A new toast for the same `LeoAgentID` (or the same chat thread) replaces the older one. Focusing that agent or opening that chat thread dismisses its toasts, including needs-input.
- **"+N more" row.** Clicking it opens the needs-you Inbox.
- **Host label for local agents.** Use the sidebar's existing machine display name.
- **`leo client` token posts** (`sender = "client:…"`) do not raise chat alerts. This is pending confirmation from the `leo` agent that the daemon push filter excludes them too.
- **Toast visual direction.** Pending Evan's mockup pick (`docs/mockups/2026-12-13-toasts/`, commit 25730d71c on the mockup branch). Step 8 isolates all styling in `LeoToastView.swift`.

## Conventions

- Swift Testing. Each new file has its own `import LeoKit`. No SuiteTrait-only suites.
- **LeoKit test (LK):**
  ```
  cd Packages/LeoKit && swiftlint lint --strict && swift test --filter <Suite>
  ```
- **Mac test (MT), run in the background:**
  ```
  cd macos && heavy env DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer xcodebuild test -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -derivedDataPath $SCRATCH/dd-mac -skipMacroValidation CODE_SIGNING_ALLOWED=NO -only-testing:GhosttyTests/<Suite>
  ```
  - Add `TEST_RUNNER_LEO_HOST_TESTS=1` for `.hostOnly` suites.
  - Also run `swiftlint lint --strict` at the repo root.
- One commit per step. The commit body says "Mac only (LeoKit holds pure logic)".

## Steps

### 1. LeoKit: presence policy and evaluator

New file `Packages/LeoKit/Sources/LeoKit/Presence/LeoPresence.swift`:

- `enum LeoPresencePolicy` with `idleThreshold = 120`, `heartbeatInterval = 60`, `ttl = 150`, `idlePollInterval = 5`.
- `struct LeoPresenceInputs: Sendable, Equatable { isToggleOn, isScreenLocked, isAsleep: Bool; idleSeconds: TimeInterval }`.
- `static func LeoPresence.isPresent(_:) -> Bool`.
- `static func LeoPresence.nextCheck(after:inputs:) -> TimeInterval?`. Returns `nil` when the toggle is off or the screen is locked, since those are event-driven.

Failing tests: `LeoPresenceEvaluatorTests`, parameterized over toggle × lock × sleep × idle.

- Idle of exactly 120 means not present (the spec uses `<`).
- Present requires all three conditions.
- `nextCheck` is `120 − idle` while present, and the poll interval while idle.

Verify: LK `LeoPresenceEvaluatorTests`.

### 2. LeoKit: heartbeat reducer

New file `Presence/LeoPresenceHeartbeat.swift`:

- `struct LeoPresenceHeartbeat`
  - `mutating func step(now: TimeInterval, isPresent: Bool, connected: Set<LeoHostID>) -> [LeoPresenceCommand]`
  - `var nextDeadline: TimeInterval?`
- `enum LeoPresenceCommand: Equatable { case put(LeoHostID), delete(LeoHostID) }`

Behavior (it tracks `lastPut: [LeoHostID: TimeInterval]`):

- Gaining presence sends PUT to every connected host.
- While present, a host gets another PUT once 60 s have passed since its last attempt. The 60 s counts from the attempt, success or not, because the 150 s TTL tolerates one miss.
- A host that connects while present gets an immediate PUT.
- Losing presence sends DELETE to every host with an outstanding PUT, then clears the table.
- A host that disconnects is forgotten with no DELETE; the TTL covers it.
- A host that reconnects while present gets a fresh PUT.

Failing tests: `LeoPresenceHeartbeatTests`.

- Gaining presence PUTs all hosts.
- No resend at 59 s; resend at 60 s.
- A new host while present gets an immediate PUT.
- Losing presence DELETEs all hosts, and never DELETEs a host that was never PUT.
- Disconnect, then reconnect while present, gives a PUT.
- `nextDeadline` is the earliest-due host.
- Not present means no commands.

Verify: LK `LeoPresenceHeartbeatTests`.

### 3. LeoKit: presence requests on the daemon client

In `Daemon/LeoDaemonClient.swift`:

- Add protocol requirements `putPresence(clientID: UUID, ttl: TimeInterval) async throws` and `deletePresence(clientID: UUID) async throws`.
- Give them a protocol-extension default that throws `LeoPresenceError.unsupported`, so existing fakes compile unchanged.
- Implement both on `LeoSocketDaemonClient`:
  - PUT `/api/v1/presence` with body `{client_id: <lowercase uuid>, platform: "mac", ttl_s: 150}`.
  - DELETE `/api/v1/presence/<lowercase uuid>`.
  - 404 and 405 map to `.unsupported` (older daemon). 2xx is success. Anything else goes through `checked`.

Failing tests: `LeoSocketDaemonClientTests`, reusing `RecordingTransport`.

- Exact method, path and body bytes, with snake_case keys.
- DELETE path.
- 404 maps to `.unsupported`.
- 500 maps to the existing error.

Verify: LK `LeoSocketDaemonClientTests`.

### 4. LeoKit: toast stack model

New file `Packages/LeoKit/Sources/LeoKit/Toasts/LeoToastStack.swift`.

`struct LeoToast: Identifiable, Equatable` has these fields:

- `id`
- `target: LeoToastTarget`, which is `.agent(LeoAgentID)` or `.chat(LeoAgentID)`
- `kind`: `.needsInput`, `.finished`, `.errored` or `.chat`
- `title` (agent · host)
- `line` (one line of plain text)
- `postedAt: Date` (wall clock, for the relative time)

`struct LeoToastStack` has these members:

- `push(_:now:)` replaces any toast with the same target.
- `dismiss(id:)` and `dismiss(target:)`.
- `setHovering(id:_:now:)` pauses and resumes, storing the remaining time.
- `tick(now:) -> [LeoToast.ID]` returns the expired toasts.
- `visible` (newest first, at most 3), `overflowCount` and `nextDeadline`.
- Constants `autoDismiss = 6` and `maxVisible = 3`. `now` is monotonic.

Failing tests: `LeoToastStackTests`.

- Cap of 3, newest on top, and `overflowCount` equals n − 3.
- Auto-dismiss happens at 6 s, not at 5.9 s.
- Hover at 4 s, hold for 10 s, then unhover: the toast dismisses 2 s later.
- Needs-input toasts never expire.
- A toast for the same target replaces the old one.
- `dismiss(target:)` clears a needs-input toast.
- When a toast expires, the next overflowed toast moves into view.

Verify: LK `LeoToastStackTests`.

### 5. LeoKit: alert routing and chat alert filter

New file `Toasts/LeoAlertRouting.swift`:

- `enum LeoAlertRoute { case toast, banner, none }`.
- `static func LeoAlertRouting.route(isLeoFrontmost:hasVisibleLeoWindow:isTargetFocusedAndVisible:) -> LeoAlertRoute`.
- `static func LeoAlertRouting.chatAlertWorthy(_ message: LeoChatMessage) -> Bool`. A message is worthy when it is from an agent, its kind is not `.system`, `.permission` or `.unknown`, and `sender == nil`.

Also in this step:

- Move the predicate at `macos/Sources/Features/Leo/Chat/LeoChatAutoOpen.swift:12` onto `chatAlertWorthy`, minus the sender clause, so auto-open behavior is unchanged.
- Add `LeoAttentionTransition.toastKind: LeoToast.Kind?`.

Failing tests: `LeoAlertRoutingTests`.

- Frontmost with a visible window routes to a toast.
- Background routes to a banner.
- A focused target routes to none, and this check comes before the frontmost check.
- Frontmost with no visible window routes to a banner.
- A chat-filter table covering every `Kind`, both directions and the sender values.

Verify: LK `LeoAlertRoutingTests`. MT `LeoChatAutoOpenTests` must show no regression.

### 6. Mac: system presence sources and client id

New file `macos/Sources/Features/Leo/Presence/LeoPresenceSources.swift`:

- `protocol LeoPresenceSystem { func idleSeconds() -> TimeInterval; var isScreenLocked: Bool { get }; func observe(_ changed: @escaping @MainActor () -> Void) -> AnyObject }`.
- Production type `LeoSystemPresenceSources`:
  - Idle comes from `CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .init(rawValue: ~0)!)`.
  - The initial lock state comes from `CGSessionCopyCurrentDictionary()["CGSSessionScreenIsLocked"]`.
  - It observes the distributed notifications `com.apple.screenIsLocked` and `com.apple.screenIsUnlocked`.
  - It observes `NSWorkspace` `willSleep`, `didWake` and `screensDidSleep`.
  - Observers hop asynchronously onto the main actor; nothing is synchronous on `queue: .main`.

New file `LeoPresenceClientID.swift`: `static func load(from defaults: UserDefaults) -> UUID`, stored under key `leo.presence.clientID`. It generates and persists the id once.

Failing tests: `LeoPresenceClientIDTests`, using `LeoInMemoryDefaults`.

- The id is stable across loads.
- A malformed stored value is regenerated.

The sources themselves are thin system glue (TDD exception: glue). They are verified live in step 11.

Verify: MT `LeoPresenceClientIDTests`.

### 7. Mac: LeoPresenceController

New file `Presence/LeoPresenceController.swift`, a `@MainActor final class`. Its init takes:

- `system: LeoPresenceSystem`
- `isToggleOn: () -> Bool`
- `connectedHosts: AnyPublisher<Set<LeoHostID>, Never>`, derived from `LeoMachineRegistry.connectionStates` filtered to `.connected`
- `client: (LeoHostID) -> (any LeoDaemonClient)?`, from `LeoRegistryMachineClients.daemon(for:)`
- `clientID: UUID`
- `uptime: () -> TimeInterval`
- `sleep: (TimeInterval) async throws -> Void`

Behavior:

- `evaluate()` builds the inputs, calls `heartbeat.step` and fires the commands concurrently, one `Task` per host.
  - Errors are logged once per host per state. `.unsupported` is logged once, then stays quiet.
  - It then schedules the next evaluation at `min(heartbeat.nextDeadline, LeoPresence.nextCheck)`.
- `toggleChanged()` and system events both call `evaluate()`.
- `willSleep` forces not-present, so the DELETEs go out.
- `relinquish() async` sends DELETE to every host that was PUT, with a 1 s bound per call.

In `LeoAttentionController.swift`, add `var onEnabledChange: (() -> Void)?`, fired from `enable()` and `disable()`.

Failing tests: `LeoPresenceControllerTests`. The fakes are a fake system, a fake `LeoDaemonClient` that records PUT and DELETE, a host `PassthroughSubject`, and a manual clock whose `sleep` suspends until advanced.

- Toggle on, unlocked and idle 10 PUTs to both local and remote.
- Advancing 60 s sends a second PUT.
- Idle reaching 120 DELETEs both.
- A lock event sends DELETE.
- The toggle callback turning off sends DELETE, and no further PUTs follow.
- A remote that connects mid-presence gets an immediate PUT.
- `.unsupported` on one host doesn't stop the other hosts.

Verify: MT `LeoPresenceControllerTests`.

### 8. Mac: toast center, overlay host and placeholder view

`Toasts/LeoToastCenter.swift` is `@MainActor @Observable`. It wraps `LeoToastStack` and takes these injected dependencies:

- `uptime` and `sleep`.
- `announce: (String) -> Void`. In production this calls `NSAccessibility.post(element: NSApp, notification: .announcementRequested, userInfo: [.announcement: …, .priority: .high])`.
- `open: (LeoToastTarget) -> Void`.

Behavior:

- `post(_:)` announces "title, line".
- `activate(id)` opens the target, then dismisses the toast.
- A timer loop drives `tick`.

`Toasts/LeoToastOverlayHost.swift`:

- Attaches one `NonDraggableHostingView` to the content view of the key Leo window. That is the `TerminalController` with a `leoSession`, falling back to `TerminalController.preferredParent`.
- Pins it top-right below the toolbar (`contentLayoutRect`), sized to fit its content so clicks outside the stack reach the terminal.
- Re-parents it on `NSWindow.didBecomeKey`.

`Toasts/LeoToastStackView.swift` handles layout only:

- VStack ordering.
- Hover is reported to the center.
- Transitions use `.move(edge: .trailing)`, or `.opacity` under `\.accessibilityReduceMotion`.
- A `TimelineView` drives the relative time.

**All styling goes in `Toasts/LeoToastView.swift`**: the card and the "+N more" row. Use the direction Evan picks from the mockups; if he hasn't picked when this step starts, build a placeholder (material card, an SF Symbol per kind, a ×) and swap it in later.

Failing tests: `LeoToastCenterTests`.

- `post` announces exactly once.
- `activate` calls `open` with the target and removes the toast.
- Advancing the clock expires a finished toast but not a needs-input toast.
- Hover pauses the timer.
- The overlay host attaches to the key Leo window and moves when the key window changes (hostOnly).

Verify: MT `LeoToastCenterTests`, plus one Peekaboo screenshot (`--capture-engine cg`), audited before posting.

### 9. Mac: alert coordinator (attention and chat → toast, banner or none)

New file `macos/Sources/Features/Leo/Toasts/LeoAlertCoordinator.swift`. Its inputs are closures:

- `isEnabled`
- `isLeoFrontmost`, which is `NSApp.isActive`
- `hasVisibleLeoWindow`
- `isAgentFocused`, from `attachCoordinator.focusedIdentity`
- `isChatVisible(agent)`: true when a window has `shownAgent == agent`, its `currentChatLayout` shows chat, the window is key, and `NSApp.isActive`
- `toasts: LeoToastCenter`
- `banners: LeoAttentionController`

Attention:

- `LeoRuntime+Attention.swift:56-60` routes transitions through the coordinator.
- The banner path keeps the existing dedupe in `LeoAttentionController.handle`.
- Errored gets the body "Error" (`LeoAttentionController.swift:23-29`).
- `focusedAgentChanged` calls `toasts.dismiss(target: .agent(id))`.

Chat:

- A new relay consumer at `LeoRuntime.swift:482-495` routes each delivery that passes `chatAlertWorthy`.
- The banner is a new `LeoChatNotification` posted through `LeoNotificationPosting`.
  - The userInfo keys are `leoChatHost` and `leoChatAgent`.
  - The body is the first line of `text`, as plain text via the LeoKit markdown stripper.
- Opening a chat thread dismisses its `.chat(id)` toasts.

AppDelegate:

- `willPresent` (:1264-1275) returns `[]` for Leo attention and chat notifications.
- `didReceive` (:1247-1262) also tries a new `leoRuntime.openChatNotification(userInfo:)`, which activates the app and calls `registry.showChat(of:in:model:)`.

Failing tests: `LeoAlertCoordinatorTests`, using a `FakeNotificationCenter` and a center with a fake clock.

- Frontmost: a needs-input transition shows a toast and no banner.
- Background: banner, no toast.
- A focused agent gets nothing.
- A chat ask whose thread is visible gets nothing.
- A chat ask in the background gets a chat banner with the right userInfo.
- `.updated`, resync, permission, system and client posts get nothing.
- Toggle off: nothing.
- Errored shows an "Error" toast.
- `openChatNotification` round-trips the userInfo.

Verify: MT `LeoAlertCoordinatorTests`, `LeoAttentionControllerTests` and `LeoAttentionIntegrationTests`.

### 10. Mac: runtime wiring and quit

- Construct `LeoPresenceController`, `LeoToastCenter` and `LeoAlertCoordinator` next to `LeoRuntime.swift:297`.
- Wire the hosts publisher from `machines.connectionStates`, and `onEnabledChange` to `presence.toggleChanged()`. Start everything in runtime start.
- On quit, `LeoRuntime.shutdown()` passes `presence.relinquish()` into `machines.shutdown(alsoAwaiting:)`.
  - Check the order: the DELETEs must go out before the tunnels are torn down. If `alsoAwaiting` runs concurrently with teardown, await relinquish first, under its own 1 s bound.
  - The main thread must not block on main-actor work.

Failing test: `LeoPresenceShutdownTests`, using the registry test rig. Shutdown issues a DELETE to each connected host before any tunnel teardown is recorded.

Verify: MT `LeoPresenceShutdownTests` and `LeoMachineRegistryTests`.

### 11. Integration gate and live E2E

This step needs the `leo` agent's daemon release.

Integration gate:

- Full Mac suite and full LeoKit suite, run with `heavy` in the background.
- swiftlint at the repo root and in LeoKit.

Live E2E, using the isolated-daemon recipe: a scratch daemon plus a second debug-app bundle id, with keystrokes filtered to `autopilot-scratch`.

- With the toggle on and Evan at the Mac, presence shows in the status output on both the local and the remote host.
- Needs-input on a local and on a remote agent shows a toast, and the phone stays silent.
- Locking the screen shows the DELETE in status, and the next trigger buzzes the phone.
- After 2 min idle, presence clears.
- On quit, the entry is gone without waiting for the TTL.
- With Leo in the background, an attention event shows a banner, and a chat ask shows a chat banner. Clicking it opens the thread.

Audit screenshots before posting.

## Risks

- **Quit ordering.** A DELETE that loses the race with tunnel teardown is best-effort; the 150 s TTL is the backstop. Step 10 tests the order.
- **Idle polling cost.** One `CGEventSource` call every 5 s while idle and unlocked. With the toggle off or the screen locked, nothing runs.
- **Lock-state key.** `CGSSessionScreenIsLocked` is undocumented. The distributed notifications are the primary signal, and if the key is missing the app assumes unlocked at launch.
- **Older daemons.** They return 404, which maps to `.unsupported`. The Mac then behaves as today, with no log spam.
- **Overlay hit-testing over a Ghostty surface.** The overlay must size to its content. Step 8 covers this with a hostOnly test plus a live check.
- **Errored banners.** These are a visible behavior change: errored agents start producing banners.
