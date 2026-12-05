# Mac remote-machine reconnect hardening

Date: 2026-12-05 · Status: draft for Evan's approval
Platform call: **Mac only.** The ssh tunnel, `LeoMachineRegistry`, `LeoDaemonLossDetector` and `LeoSidebarFeed` exist only on Mac. iOS reconnects its stream without a tunnel (`Fleet.swift`), and B-475 already fixed its backoff. No daemon change.

## Problem

On a slow or jittery link, the laptop's Mac app loses Dionysus and often needs a manual Reconnect. The trigger on 2026-12-05 was a Wi-Fi uplink saturated by Backblaze: ping averaged 166 ms with a 986 ms max. The daemon was healthy (<50 ms per request). The app turns latency into outages:
- Any end of the event stream disconnects the feed, and `daemonStoppedAnswering` tears down the ssh master (`LeoMachineConnection.swift:104`).
- Hard deadlines are short: 1 s for `/health`, 5 s for list and `/state`, 6 s for tunnel readiness. A single timeout disconnects.
- The registry backoff goes 1 → 60 s and resets on connect, so repeated flaps leave long dead windows.
- Every reconnect refetches all chat threads (~103 KB) and the inbox, even when nothing was missed.
- Nothing reacts to wake or network changes, except app activation for machines that have already failed.

## Behavior

1. **A stream blip keeps the tunnel.**
   - When the event stream ends or errors while the ssh process is alive, the app redials the stream over the same tunnel, with its own backoff of 0.5, 1, 2, 4, then 8 s (capped).
   - The tunnel is torn down and rebuilt only when:
     - (a) the ssh process exits, or
     - (b) 3 consecutive `/health` probes over the tunnel fail.
2. **One slow request is not an outage.**
   - Timeouts become: `/health` 5 s, list and `/state` 15 s, chat requests 15 s, tunnel readiness 20 s.
   - A single request timeout never disconnects. Only rule 1's conditions (or a failed connect) change the machine's state.
   - These are fixed values in named constants. No RTT-adaptive logic.
3. **Backoff resets on stability, not on connect.**
   - The registry's reconnect backoff resets only after a connection has stayed up for 30 s (same rule as B-475).
   - Cap is 30 s, down from 60.
4. **Wake and network changes recover at once.**
   - On system wake (`NSWorkspace.didWakeNotification`), on a network path change (`NWPathMonitor`: interface or satisfied status changes), and on app activation (existing), the app does two things:
     - It probes every *connected* remote machine with one `/health`. A failure applies rule 1(b) counting.
     - It retries every *failed* machine immediately, skipping the backoff wait.
5. **Reconnect resyncs chat only when something was missed.**
   - The app keeps the last `hello` `boot_id` and the last event `seq` per machine.
   - On a stream redial, if `boot_id` is unchanged and the new `hello.seq` equals the last seen `seq`, it skips the chat-thread and inbox resync.
   - Otherwise (a gap, a daemon restart, or a tunnel rebuild with unknown state) it does one resync. (The inbox only calls `threads()` on daemons without the open-asks route, so it needs no change.)
6. **ssh dead-peer detection.**
   - Add `ConnectTimeout=10`.
   - Keep `ServerAliveInterval=15` and `ServerAliveCountMax=3` (about 45 s); rule 1(b) catches a dead daemon sooner.
7. **UI.** It is unchanged in kind. Rows stay visible while reconnecting (as today), and the machine header dot shows connecting.
   - A stream redial that succeeds within its first two attempts changes neither the connection state nor the header dot. Activity indicators may refresh.
   - Manual Reconnect stays available.

## Testing

Unit tests with the existing fakes (`LeoManualSleeper`, `LeoFakeTunnel`, the injectable `Clock`). One test per behavior:
- a stream end with ssh alive redials and does not rebuild the tunnel
- 3 failed health probes rebuild it
- an ssh exit rebuilds it
- a single fetch timeout keeps the machine connected
- the backoff resets only after 30 s up, with a cap of 30 s
- wake, path change and activation each probe connected machines and retry failed ones without waiting
- the chat resync is skipped on a same-boot, no-gap redial and runs once on a gap or boot change

Real-world check: on Dionysus, put a scratch latency proxy (300–1000 ms jitter plus 30 s stalls) between a debug app and an isolated scratch daemon reached through an ssh Machine. The app must stay connected without a manual Reconnect, and the logs must show redials rather than tunnel rebuilds.

## Out of scope

- Daemon changes: stream resume, `threads?since=`.
- iOS.
- Proxy/Authelia paths.
- Backblaze or Wi-Fi tuning on the laptop (an owner action).
