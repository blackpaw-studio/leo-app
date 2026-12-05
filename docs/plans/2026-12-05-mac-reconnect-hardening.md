# Mac remote-machine reconnect hardening — implementation plan

Spec: `docs/specs/2026-12-05-mac-reconnect-hardening.md` (the spec wins if they conflict). **Mac only.** The one LeoKit change makes `LeoReconnectBackoff` public and changes nothing on iOS.

## Resolved questions (orchestrator, 2026-12-05)
- **This Mac (local socket):** keeps today's stream-end and wake-liveness behavior. Only remote machines change.
- **Chat timeouts:** "chat requests 15 s" raises only `LeoChatClient`'s default, from 10 s to 15 s. The 30 s mutation and 300 s transfer timeouts stay.
- **Health probes:**
  - Each redial attempt probes `/health` before resubscribing.
  - Probes from redials and from wake, path, and activation all feed one consecutive-failure count per host.
- **Inbox:** no change. It calls `threads()` only on old daemons, so the spec was amended and the old step 8 dropped.
- **Redial hello:** it may refresh activity (`prepareRecovery`). Within the first 2 attempts, connectivity, `machineStatuses`, and the header dot must not change.
- **Manual Reconnect:** builds a fresh backoff.
- **NWPathMonitor:** no debounce beyond `isMeaningfulChange`.
- **Latency check:** Dionysus has no passwordless sudo, so it uses a scratch Python asyncio TCP delay proxy instead of pf/dnctl.

## Verify (run from `macos/`)
- **Build:** run in the background:
  `heavy xcodebuild build-for-testing -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -packageAuthorizationProvider netrc -skipMacroValidation -derivedDataPath build/DD CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ENABLE_HARDENED_RUNTIME=NO`
- **Targeted tests:** run from a bash script:
  `xcodebuild test-without-building -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DD -parallel-testing-enabled NO -only-testing:GhosttyTests/<Suite>`
- **If Xcode 27.2 fails:** prefix the commands with `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer`.
- **If the console is locked:** use the in-host runner in LEO.md.
- **LeoKit:** `swift test --package-path Packages/LeoKit --filter LeoReconnectBackoff`

## Steps
Each step starts from a failing test and ends in one commit.

1. **Timeouts and ssh (rules 2, 6).**
   - Add a `LeoConnectionTimeouts` enum: health 5 s, list/state 15 s, chat 15 s, readiness 20 s.
   - Apply it at:
     - `LeoMachineConnectionEnvironment.swift:192`
     - `LeoSidebarFeed+Fetch.swift:52,95`
     - `LeoSocketActivityClient.swift:36`
     - the `LeoSocketDaemonClient` default
     - `LeoChatClient.swift:118`
     - `LeoTunnel.swift:25`
   - Add `ConnectTimeout=10` at `LeoSSHCommand.swift:46`.
   - Tests:
     - `LeoTunnelReadinessTests/staysPendingPastSixSecondsUntilTwenty`
     - `LeoSSHCommandTests/tunnelArgumentsSetConnectTimeout`
2. **A single timeout never disconnects (rule 2).**
   - Verify the `observedState` path at `LeoRuntime+Machines.swift:160`.
   - Test: `LeoDisconnectedStateTests/singleListTimeoutKeepsRemoteConnected`.
3. **Backoff resets only once the connection is stable (rule 3).**
   - Make `LeoReconnectBackoff` public and inject a clock into the registry.
   - Keep one backoff per host: initial 1 s, maximum 30 s, `stableAfter` 30 s.
   - Remove the 60 s maximum and the reset-on-connect at `:311`.
   - Tests:
     - `backoffResetsOnlyAfterThirtySecondsUp`
     - `backoffCapsAtThirtySeconds`
4. **Count health failures (rule 1b).**
   - Add `recordHealth(_:ok:)`.
   - The third consecutive failure calls `daemonStoppedAnswering`, which rebuilds the tunnel.
   - A success or a new connection generation resets the count.
   - Tests:
     - `threeFailedHealthProbesRebuildTunnel`
     - `nonConsecutiveFailuresKeepTunnel`
5. **Redial the stream over the live tunnel (rules 1, 7).**
   - Add `Hosts/LeoStreamRedialer.swift`, with injected `subscribe`, `probeHealth`, `sleep`, `onHealth` and `onRedialing`.
   - Back off from 0.5 s to 8 s, probing `/health` before each attempt.
   - From the third attempt, show `.connecting`, in `machineStatuses` only.
   - Wire it into `tunnelledDaemon` in `LeoRuntime+Machines.swift`, for remote machines only.
   - Log each redial attempt and why each tunnel rebuild happened.
   - Tests:
     - `streamEndWithSSHAliveRedialsWithoutRebuild`
     - `sshExitRebuildsTunnel`
     - `LeoStreamRedialerTests/redialWithinTwoAttemptsShowsNoStateChange`
     - `LeoStreamRedialerTests/thirdAttemptShowsConnecting`
6. **Recover on wake, path change and activation (rule 4).**
   - Add a `LeoRecoveryTriggerSource` protocol. The production `LeoSystemRecoveryTriggers` combines three sources:
     - `NSWorkspace` `didWake`
     - `didBecomeActive`, moved out of the registry at `:72`
     - `LeoNetworkPathMonitoring`, a wrapper around `NWPathMonitor`
   - Add a pure `LeoNetworkPathSnapshot.isMeaningfulChange(from:)`.
   - The registry's `recover()` probes each connected remote once and connects each failed one immediately.
   - Remove the remote-feed `checkLiveness` at `LeoRuntime.swift:596`.
   - Tests:
     - `{wake,pathChange,activation}ProbesConnectedAndRetriesFailedAtOnce`
     - `LeoNetworkPathSnapshotTests`
7. **Resync chat only when something was missed (rule 5).**
   - Hello is parsed at `LeoActivityClient.swift:340`. The Mac sees it at `LeoSidebarFeed.swift:356,386` and forwards chat at `:321`.
   - Add a per-host `Chat/LeoChatResyncGate` that records the boot ID and the last seq:
     - Skip the resync only when the boot is the same and the hello's seq equals the last seq.
     - Gap and snapshot events always resync.
     - Reset the gate on each new connection generation.
   - The synthetic `.resync` in `chatMachineConnected` (`:138`) goes only to machines without an event stream.
   - Tests:
     - `sameBootNoGapRedialSkipsResync`
     - `gapRedialResyncsOnce`
     - `bootChangeResyncsOnce`
     - `tunnelRebuildResyncsOnce`
8. **Integration gate.**
   - Check the load average, then run the full `GhosttyTests` suite under `heavy` in the background.
   - Run `swiftlint lint --strict --quiet`.
   - The orchestrator runs a `review.concurrency` review.

## Real-world check (on Dionysus, never against production)
- **Scratch daemon:** follow the `isolated-leo-daemon-recipe` memory (`env -i`, `-c` scratch config, socket under `/private/tmp/claude-501/leoe2e`, versioned `go build`, stub claude, agent `autopilot-scratch`).
- **Scratch sshd:** 127.0.0.1:2222, running as the user, with its own host key.
- **Delay proxy:** a Python asyncio TCP proxy on 127.0.0.1:2223 in front of port 2222. It adds 300–1000 ms of jitter per chunk and a 30 s stall every few minutes.
- **Debug app:** `studio.blackpaw.leo.macos.debug`; copy the bundle if it's locked.
  - Point `HOME`, `CFFIXED_USER_HOME` and `TMUX_TMPDIR` at scratch.
  - Add a machine using `ssh -p 2223 localhost` with the scratch socket.
  - Never click rows.
- **Pass:** over 10 minutes, the log shows redials, and tunnel rebuilds happen only during the stalls. A Peekaboo screenshot shows the header dot connected and no Reconnect banner.
- **Cleanup:** stop everything and delete the copied bundle's defaults domain.

## Risks
- **Redial wiring:** it hooks into `prepareRecovery` and must not flicker the header dot.
- **Synthetic resync gating:** needs a has-event-stream flag on `LeoMachineDaemon`.
- **Network roaming:** bursts of path changes cause bursts of cheap probes. Accepted.
