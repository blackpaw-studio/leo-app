# Mac presence holds iOS pushes + Mac in-app toasts

Date: 2026-12-13 · Platforms: Mac + daemon (iOS unchanged) · Status: draft

## Goal

When Evan is at the Mac with Leo notifications on, the Mac is the one place he
gets alerted: the daemon stops pushing to iOS, and the Mac shows the alert as an
in-window toast (Leo frontmost) or a macOS banner (Leo in background).

Platform call: Mac app + leo daemon. iOS needs no change. Its pushes just stop
arriving while the Mac holds them, and its local, in-app behavior stays the same.

## Decisions (Evan, 2026-12-13)

1. "At the Mac" means Leo is running, the screen is unlocked, and there was HID input in any app in the last 120 s.
2. In-app notifications are toasts only. There is no bell or history panel, because the needs-you Inbox already serves as history.
3. The Mac claims presence only while Agents ▸ Agent Notifications is on. With it off, iOS pushes behave exactly as today.

## Behavior

### Presence (Mac → every connected host)

- The Mac is *present* when all three hold: notifications toggle on, screen unlocked, and `CGEventSource.secondsSinceLastEventType(.combinedSessionState, anyInput) < 120`.
- While present, the Mac heartbeats every connected daemon host, local and remote Machines, every 60 s. Each heartbeat is `PUT /api/v1/presence {client_id, platform: "mac", ttl_s: 150}`.
- `client_id` is a stable per-install UUID kept in the app's defaults.
- On losing presence (idle, lock, sleep, toggle off, quit), the Mac sends `DELETE /api/v1/presence/{client_id}` on a best-effort basis. The TTL covers crashes and network loss.
- Each host keeps its own presence. Pushes are per host, so every host needs the signal.

### Daemon (leo repo, reviewed and merged by the `leo` agent)

- The daemon keeps presence in memory only, as `client_id → expires_at`. Nothing is persisted, and a restart clears it.
- Notifier gets a new gate next to `n.allow` (notifier.go:262, :370). While any presence entry is unexpired, relay sends for attention and chat events are dropped, not queued. The Mac already showed that alert.
- Presence routes are authed like the other `/api/v1` routes: operator socket or device token.
- Presence is exposed read-only in status or debug output, so "why didn't my phone buzz" can be answered.
- Changing `push.*` config is out of scope. Per-state policy still applies when there is no presence.

### Mac alerts

- Alert sources:
  - Existing: attention transitions to needs-input, finished and errored (`LeoAttentionController`).
  - New: chat outbound messages and asks from agents, matching the daemon's push filter (no permission or system kinds).
- No alert for the agent or chat thread that is currently focused and visible. This is the existing `shouldNotify` rule, now extended to chat.
- Routing:
  - **Leo frontmost:** in-window toast, with no macOS banner.
  - **Leo not frontmost:** macOS banner, as today.
- All of this requires the notifications toggle on, which is unchanged.

### Toasts

- Toasts stack in the top-right of the key Leo window, newest on top, 3 visible at most. Further toasts collapse into a "+N more" row.
- Content: agent name · host, a one-line kind ("Needs your input", "Finished", "Error", or the first line of the chat message as plain text), and a relative time.
- Behavior:
  - Auto-dismiss after 6 s. Hovering pauses the timer.
  - Click opens the agent, or for chat, the chat thread, then dismisses.
  - An × closes the toast.
  - Needs-input toasts don't auto-dismiss.
- Accessibility: VoiceOver announces each new toast, and Reduce Motion swaps the slide-in for a fade.
- The visual design comes from a mockup that Evan approves before implementation.

## Out of scope

- An iOS presence signal, i.e. muting the Mac while Evan is on the phone.
- Queuing held pushes for later delivery.
- A notification history panel, quiet hours, and per-kind Mac toggles.
- Moving the toggle into the Settings window.

## Testing

- **Daemon:**
  - Notifier skips relay sends while presence is live and sends again after TTL expiry or DELETE. Use an injected clock.
  - Routes check auth.
- **LeoKit/Mac:**
  - The presence evaluator (toggle × lock × idle → present) is a pure function with injected idle and lock sources.
  - The heartbeat scheduler sends PUT on gaining presence and every 60 s, and DELETE on losing it, to every connected host. Use a fake clock and fake client.
  - Alert routing: frontmost → toast, background → banner, focused agent or thread → none.
  - The toast stack model covers cap, collapse, auto-dismiss, hover pause, and needs-input persistence.
- **Live E2E:** at the Mac with the toggle on, trigger needs-input on a local and a remote agent. A toast appears and the phone stays silent. Lock the screen, trigger again, and the phone buzzes.

## Risks

- After Evan walks away, the phone stays quiet for up to about 2 min of idle plus a 150 s TTL. That is accepted per decision 1.
- A host the Mac isn't connected to gets no presence and keeps pushing. Acceptable, since the Mac can't show that host's alerts anyway.
