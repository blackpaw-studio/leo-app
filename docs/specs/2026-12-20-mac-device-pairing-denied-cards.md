# Mac device pairing for denied-action cards

Status: draft for Evan's approval, 2026-12-20. Depends on leo PR #380 (cd570750).

## Problem
When auto mode denies a tool call, leo #380 posts a permission card (`permission.denied: true`).
Answering it requires an operator credential. iOS already sends a Bearer device token over HTTPS.
The Mac answers over the unix socket (local, or SSH-forwarded for Machines) with no auth,
so its Allow gets a 403. #380 merges only once the Mac can answer.

## Platform call
- Pairing and Bearer: **Mac only**. iOS is already paired and already sends Bearer.
- Denied-card rendering (reason, full input, new closed reasons): **both**, logic in LeoKit.

## Behavior
1. **Automatic pairing, on demand.** On the first Allow or Deny of a denied card for a daemon
   with no stored token, the app:
   - runs `leo pair --json`, locally via `LeoCLI` or for a remote Machine over the existing SSH
     mux (`LeoMachineRegistry+Exec`);
   - redeems the code with `POST /api/v1/pair` on that daemon's socket, using
     `device_name: "Leo for Mac (<host name>)"`;
   - stores the token and sends the answer.

   No code to paste, no prompt. A spinner shows on the button while this runs.
2. **Token storage.** Data-protection Keychain (`kSecUseDataProtectionKeychain`), service
   `studio.blackpaw.leo.mac.daemon`, account = `daemon_id`, `AfterFirstUnlockThisDeviceOnly`,
   app-scoped (no shared access group). The Keychain helper moves from iOS `SecretsClient` into
   LeoKit so both apps share it. Each Machine records its `daemon_id` (taken from the pair output)
   next to its host config.
3. **Bearer on the wire.** `LeoSocketChatTransport` adds `Authorization: Bearer <token>` to every
   chat request for a daemon that has a token. leo confirmed other socket routes ignore it.
4. **401 on answer means the token was revoked.** Delete the token, re-pair once, retry once.
   If that fails, show the existing "Couldn't answer: …" notice.
5. **Pair errors.**
   - 429 (rate limited): "Too many pairing attempts, try again in a minute".
   - 503 (devices unavailable): "This daemon has device pairing turned off (web.enabled)".
   - CLI missing or SSH down: the existing machine-unreachable message.
6. **Denied-card UI (Mac and iOS).**
   - Header "Auto mode blocked this", with `permission.reason` underneath.
   - The full tool input in a monospaced, selectable, scrollable block, never truncated,
     because it is exactly what Allow permits.
   - Allow and Deny buttons.
   - Closed states:
     - `used` → "Allowed: ran once"
     - `revoked` → "Revoked"
     - `expired` → "Expired"
     - existing states unchanged
7. **Settings.** Settings → Machines shows per machine "Approvals: Paired · <device id>"
   or "Not paired", with **Re-pair** and **Forget token**. Revoking still goes through
   `leo devices revoke` (CLI only).
8. **What's New entry.** "Approve blocked actions from Leo Chat on Mac."

## Accepted risk (Evan, 2026-12-20)
Same-UID agents can run `leo pair` or read `~/.leo` tokens themselves, so this is no boundary
against a determined agent. leo documents this in `docs/configuration/chat.md`, under
"Denied actions → Threat model".

## Out of scope
- Separate OS user for agents.
- Token rotation.
- A revoke UI.
- Pairing for anything other than chat answers.

## Verification
- Unit tests in LeoKit/Mac with a fake runner and transport. Cases:
  - no token → pair → answer carries Bearer
  - 401 → re-pair once → retry
  - 429 and 503 surfaced
  - remote Machine pairs via the SSH runner
  - Keychain keyed by daemon_id
- Card tests:
  - full input not truncated
  - closed reasons map to the right labels
- Live E2E against an isolated daemon built from #380, following the isolated-leo-daemon
  recipe:
  - a denied card from a stub agent → Allow on the Mac → the grant is used
  - `leo devices revoke` → the next Allow re-pairs automatically
