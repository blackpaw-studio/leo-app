# Plan: Mac device pairing for denied-action cards

Spec (source of truth): docs/specs/2026-12-20-mac-device-pairing-denied-cards.md
Daemon: leo PR #380, branch `feat/chat-approve-denied-action`. Its head is now d349a0a4; the spec cites cd570750. Build and test against the PR head.
Platform: pairing and Bearer are **Mac only**. Denied-card rendering is **both**, with the logic in LeoKit. iOS keeps its HTTPS Bearer and gets no re-pair.

## Contract facts the plan relies on (verified in #380 and leo main)
- `leo pair --json` → `{daemon_id, name, urls[], pairing_code, warnings[], expires_at, qr_payload}`. On failure, stdout is `{"error":"web_disabled"|…,"message"}` with a non-zero exit.
- Socket `POST /api/v1/pair` `{pairing_code, device_name}` → `{ok, data:{device_id, token}}`.
  - Errors are `{ok:false, error:"<text>"}` with no `code`: 401 bad or used code, 400 bad name, 429 (`Retry-After`), 503.
  - `device_name` must be 1–64 printable runes (`internal/devices`, `maxNameRunes = 64`).
- Answer route: a bad Bearer gets 401 `invalid or revoked token`, checked before the card is looked up. No header on a denied card gets 403. Other socket routes ignore the header.
- Card: `kind: permission` and `permission {tool, summary, denied, reason}`.
  - `summary` is the canonical input. `text` repeats it with a prefix.
  - Buttons are `allow` ("Approve") and `deny` ("Deny").
  - `closed_reason` ∈ `used | revoked | expired` on an `answered` card.

## Where the logic lives
- **LeoKit** holds the pure and protocol-seamed logic: the Keychain helper, the card model and labels, Bearer injection, the pairing coordinator, the socket redeemer, the device name and the 401 retry policy. `swift test` there is fast, and there is precedent in `LeoWhatsNewSelection` and presence. The cost is `public` API and `swiftlint --strict` in `Packages/LeoKit`.
- **Mac**:
  - pair-code sources (LeoCLI or SSH)
  - the daemon-id store
  - the credential store instance
  - runtime wiring, the card view, Settings and What's New
- **iOS**: the card cell and the `SecretsClient` swap.
- **Dependency injection.** `LeoDevicePairingCoordinator` is an `actor` that `LeoRuntime` builds once and passes into `LeoChatPaneModel`, `LeoInboxModel`, the settings model and the chat-client factories. There is no singleton and no static shared instance.

## Commands
- LeoKit: `cd Packages/LeoKit && DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer swift test --filter <Suite> && swiftlint lint --strict`
- LeoFeatures (iOS): `cd ios/LeoFeatures && DEVELOPER_DIR=/Applications/Xcode-26.5.0.app/Contents/Developer swift test --filter <Suite>`
- Mac, targeted. Run it in the background under `heavy`, because the build is heavy:
  `cd macos && heavy env DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer xcodebuild test -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -derivedDataPath $SCRATCH/dd-pair -skipMacroValidation CODE_SIGNING_ALLOWED=NO -parallel-testing-enabled NO -only-testing:GhosttyTests/<Suite>`
  Later rounds use `test-without-building` against the same derived data.
- iOS app, targeted, background, under `heavy`:
  `cd ios && xcodegen && heavy env DEVELOPER_DIR=/Applications/Xcode-26.5.0.app/Contents/Developer xcodebuild test -project Leo.xcodeproj -scheme Leo -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath $SCRATCH/dd-pair-ios CODE_SIGNING_ALLOWED=NO -only-testing:LeoTests/<Suite>`
  Confirm the scheme name with `xcodebuild -list` first. `xcodebuild test` boots and releases its own simulator.
- Lint, both parts, every step:
  - root `swiftlint lint --strict --fix`, which skips LeoKit
  - `cd Packages/LeoKit && swiftlint lint --strict`, which CI runs separately (memory `ci-lints-leokit`)
- Delete `$SCRATCH/dd-pair*` at the end.

## Steps

### 1. Keychain spike (Mac, gate for Q1)
- Write a throwaway probe, not committed. A tiny macOS app target signed like the debug app (Apple Development, no provisioning profile) calls `SecItemAdd`, `SecItemCopyMatching` and `SecItemDelete` with `kSecUseDataProtectionKeychain: true`, the service `studio.blackpaw.leo.mac.daemon` and `AfterFirstUnlockThisDeviceOnly`.
- Expected: `errSecMissingEntitlement` (-34018). `macos/Ghostty.entitlements` has no `keychain-access-groups` or `application-identifier` entitlement and the project has no provisioning profile. The existing `LeoPluginSystemKeychain` uses the legacy login keychain.
- Report the status codes to the orchestrator. Step 2 builds the helper with a `useDataProtectionKeychain` flag either way. Q1 decides the Mac value.

**Spike result (2026-12-20):** a command-line probe signed both ad hoc and with Apple Development, no provisioning profile, got `SecItemAdd` = -34018 (`errSecMissingEntitlement`), `SecItemCopyMatching` = -25300, `SecItemDelete` = -34018 with `kSecUseDataProtectionKeychain: true`. Decision (orchestrator, Q1): the Mac uses the legacy login keychain (`useDataProtectionKeychain: false`), same service and account, matching `LeoPluginSystemKeychain`. No profile or release-signing change.

### 2. Keychain helper moves to LeoKit (both; iOS must not break)
- New `Packages/LeoKit/Sources/LeoKit/Keychain/LeoKeychainStore.swift`:
  - `public protocol LeoSecretStoring: Sendable` with `data(account:) throws(LeoKeychainError) -> Data?`, `set(_:account:)` and `delete(account:)`.
  - `public struct LeoKeychainStore: LeoSecretStoring`, initialised with `(service:, accessibility: = AfterFirstUnlockThisDeviceOnly, useDataProtectionKeychain: Bool)`. It updates first and adds when the update fails, as iOS does today. It sets no access group.
  - `static func baseQuery(service:account:…) -> [String: Any]`, a pure function.
  - `public struct LeoKeychainError: LocalizedError { status: OSStatus }`.
- iOS: `SecretsClient.liveValue` (`ios/LeoFeatures/Sources/LeoFeatures/Dependencies/SecretsClient.swift:28-57`):
  - Delegates to `LeoKeychainStore(service: "studio.blackpaw.leo.ios.daemon", useDataProtectionKeychain: true)`. On iOS that flag is a no-op; `LeoPushSharedStore` already sets it on iOS.
  - The account stays the daemon id and the payload stays the JSON-encoded `DaemonSecrets`, so no data moves.
  - Delete the private SecItem code. `KeychainError` becomes a typealias of `LeoKeychainError`, or is mapped to it.
- Failing tests first, `LeoKeychainStoreTests` (LeoKit):
  - `baseQuery` carries service, account, accessibility and the data-protection flag exactly as given, with no `kSecAttrAccessGroup`.
  - The iOS parameters reproduce today's query, field for field.
- Verify: the LeoKit filter, then the full `ios/LeoFeatures swift test`, which must show no regressions.

### 3. Denied-card model and labels (LeoKit, both)
- `Chat/LeoChatModels.swift`:
  - Add `public struct LeoChatPermission: Codable, Equatable, Sendable {tool, summary, denied, reason?}`. `denied` uses `decodeIfPresent ?? false`.
  - Add `LeoChatMessage.permission: LeoChatPermission?` with `decodeIfPresent`.
  - Add `var isDeniedAction: Bool`.
- New `Chat/LeoDeniedActionCard.swift`:
  - `public struct LeoDeniedActionCard { header = "Auto mode blocked this", reason: String?, input: String }`.
  - `init?(message:)` succeeds only for a denied permission. `input` is `permission.summary` verbatim, with no reformatting, trimming or truncation.
- New `Chat/LeoChatClosedLabel.swift`, `public static func text(for: LeoChatMessage) -> String?`, for non-question cards:
  - Answered in terminal: "Answered in terminal".
  - Answered: "Answered: …".
  - `state == "expired"` or `closed_reason == "expired"`: "Expired".
  - `used`: "Allowed: ran once".
  - `revoked`: "Revoked".
  - Today's three labels must come out unchanged.
- Failing tests first:
  - `LeoChatPermissionDecodingTests`: the #380 card JSON from the contract section decodes, and an old card without `permission` still decodes.
  - `LeoDeniedActionCardTests`: a 64 KiB summary comes through byte-identical. A non-denied permission gives nil.
  - `LeoChatClosedLabelTests`: parameterized over every state and reason pair, the existing labels included.

### 4. Bearer on the socket and a distinguishable 401 (LeoKit, Mac uses it)
- `Chat/LeoChatClient.swift:61-73`:
  - `LeoSocketChatTransport.init(socketPath:transport:bearer: (@Sendable () async -> String?)? = nil)`.
  - `send` returns a copy of the request with `headers["Authorization"] = "Bearer <t>"` when the provider returns a non-empty token. The request passed in is never mutated.
- `settle` (`:245-257`): a 401 throws the new `LeoChatAnswerError.unauthorized`. 403 and everything else keep their current path.
- Failing tests first, `LeoChatClientTests`, using the existing socket stub at `:179`:
  - Each request through the socket transport carries the header when a token is given, and none when there is no provider or the provider returns nil.
  - An answer that gets 401 throws `.unauthorized`. The existing 409 and 400 cases are unchanged.

### 5. Pairing coordinator, redeemer and retry policy (LeoKit, Mac uses it)
- New `Remote/LeoDevicePairing.swift`:
  - `LeoPairingTicket {daemonID, pairingCode}`.
  - `LeoDeviceCredential: Codable {deviceID, token}`, stored as JSON.
  - `public enum LeoDevicePairingError: LocalizedError, Equatable`:
    - `rateLimited`: "Too many pairing attempts, try again in a minute"
    - `devicesUnavailable`, used for both 503 and CLI `web_disabled`: "This daemon has device pairing turned off (web.enabled)"
    - `unreachable(message)`: the Mac passes its existing message
    - `codeRejected`, `invalidName`, `failed(String)`
- Protocols, each keyed by `LeoHostID`:
  - `LeoPairCodeSource.ticket(for:)`
  - `LeoPairRedeeming.redeem(_ ticket:, deviceName:, host:) -> LeoPairingGrant`, reusing `Remote/LeoPairing.swift:63`
  - `LeoDaemonIdentityStoring`: `daemonID(for:)` and `setDaemonID(_:for:)`
- `LeoSocketPairRedeemer: LeoPairRedeeming`:
  - Built from a `(LeoHostID) -> (any LeoChatTransport)?` closure.
  - POSTs `/api/v1/pair` and maps 400, 401, 429 and 503 to the error cases.
  - A nil transport throws `.unreachable`.
- `public actor LeoDevicePairingCoordinator`:
  - Init: `(codes:, redeemer:, secrets: any LeoSecretStoring, identities:, deviceName: String)`.
  - `credential(for:)`: cached, otherwise read from the Keychain at account = the stored daemon id.
  - `ensureCredential(for:)`: single-flight per host, so two quick clicks pair once. It runs ticket → redeem → store under the ticket's `daemonID` → record the daemon id.
  - `repair(for:)` = forget, then ensure.
  - `forget(host:)` deletes the token only. It does not revoke anything on the daemon.
  - `nonisolated func bearer(for:) -> @Sendable () async -> String?`
- `public enum LeoOperatorAnswer`:
  - `static func run<T>(host:, needsCredential: Bool, pairing:, _ request:) async throws -> T`
  - When `needsCredential` is set and there is no credential, it calls `ensureCredential` before the request.
  - On `.unauthorized` it calls `repair` once and retries once. A second failure is thrown.
- `public enum LeoDeviceName { static func mac(computerName:) -> String }`:
  - Produces `Leo for Mac (<name>)`.
  - Strips control characters and truncates the name so the result is at most 64 runes.
- Failing tests first, with fakes for the source, the redeemer, the secrets and the identity store:
  - `LeoDevicePairingCoordinatorTests`:
    - No token → pair → a Bearer is now provided.
    - The Keychain account is the ticket's `daemon_id`, not the host id.
    - Two concurrent `ensureCredential` calls redeem once.
    - `forget` clears the Bearer.
  - `LeoOperatorAnswerTests`:
    - 401 → re-pair once → the retry succeeds.
    - A second 401 is thrown after exactly two pairings.
    - A non-denied answer with no token is sent without pairing.
  - `LeoSocketPairRedeemerTests`: 429 → `.rateLimited`, 503 → `.devicesUnavailable`, 401 → `.codeRejected`, and the body carries the device name.
  - `LeoDeviceNameTests`: a long name is truncated to 64 runes, and control characters are stripped.

### 6. Pair-code sources and the daemon-id store (Mac)
- `MenuBar/Pairing/LeoPairingService` (`LeoPairing.swift:144-166`):
  - Extract the stdout/status → payload-or-`LeoPairingError` mapping into a `static` function shared by the local and remote paths.
  - Keep the Mac `LeoPairingPayload` and `LeoPairingError`. New types use `LeoDevicePairing*` names, because LeoKit already declares `LeoPairingPayload` and `LeoPairingError`.
- New `Hosts/LeoMachinePairCodeSource.swift: LeoPairCodeSource`:
  - `.local` → `LeoPairingService.pair()`, which uses the bundled helper first.
  - A remote host → `makeCommandRunner(for:)` (`Hosts/LeoMachineRegistry+Exec.swift:11`) runs `LeoCommand(argv: [config.remoteLeoPath, "pair", "--json"], …)`.
  - Error mapping:
    - `LeoCommandError.disconnected` or SSH status 255 (remote), and `LeoPairingError.unavailable` when the CLI is missing (local) → `.unreachable("<machine> is unreachable")`, matching `Settings/LeoSettingsPaneState.swift:105`.
    - `webDisabled` → `.devicesUnavailable`.
    - An expired payload → `.failed`.
- New `Hosts/LeoDaemonIdentityStore.swift: LeoDaemonIdentityStoring`:
  - A `[hostKey: daemonID]` map in UserDefaults under `leo.hosts.daemonIDs`, kept beside `leo.hosts` and owned by `LeoHostStore`.
  - Why not a field on `LeoHostConfiguration`: the struct is `Hashable`, and a new field would change config equality the moment pairing records an id, which can churn the machine connection. A field also can't cover This Mac.
  - Deleting a host removes its entry.
- Failing tests first:
  - `LeoMachinePairCodeSourceTests`, with a scripted command runner and the `PairFixtures` from `LeoPairDeviceTests`:
    - A remote host runs `<remoteLeoPath> pair --json` through the SSH runner.
    - A disconnect maps to unreachable.
    - `web_disabled` maps to devices unavailable.
    - Local goes through `LeoCLI`.
  - `LeoDaemonIdentityStoreTests`: round trip, and host removal clears the entry.

### 7. Runtime wiring (Mac)
- Construct the coordinator once in `LeoRuntime`:
  - secrets: `LeoKeychainStore(service: "studio.blackpaw.leo.mac.daemon", useDataProtectionKeychain: <Q1>)`
  - device name: `LeoDeviceName.mac(computerName: SCDynamicStoreCopyComputerName ?? ProcessInfo.hostName)`
  - redeemer: per-host transports built from the same socket path and transport as chat
- Pass `bearer: coordinator.bearer(for: host)` into both chat-client factories:
  - `LeoChatFeedSignal.swift:44` `makeClient(socketPath:transport:)`, called for remote hosts at `Integration/LeoRuntime+Machines.swift:214`
  - the local chat-client construction in `LeoRuntime.swift`
- Inject the coordinator into `LeoChatPaneModel` and `LeoInboxModel`.
- Wiring only, so there is no new unit test. The build plus the step 8 tests cover it.

### 8. Answer path, spinner and errors (Mac)
- `Chat/LeoChatAnswering.swift:20-32`:
  - `perform` and `answer` take `host:`, `pairing:` and `needsCredential:` (`message.isDeniedAction`), and wrap the request in `LeoOperatorAnswer.run`.
  - A `LeoDevicePairingError` maps to `.failed(error.localizedDescription)`, so the existing "Couldn't answer: …" notice (`LeoChatPaneModel.swift:314`) shows the spec's strings.
- `LeoChatPaneModel.answer` (`:295`) and `LeoInboxModel.answer` (`:352`) pass the host and the message's `isDeniedAction`.
- Per-button spinner:
  - `LeoChatAnswerHost` gets `answeringValue: [String: String]` (message id → the value being answered).
  - `LeoChatAskControls` (`LeoChatMessageRow.swift:157-207`) shows a `ProgressView` in the tapped button only, while every button is disabled.
- Failing tests first, `LeoChatAnsweringTests`, with a fake client and coordinator:
  - A denied card with no token pairs, then answers.
  - 401 → re-pair → retry → answered.
  - 429 and 503 → `.failed` with the spec's exact text.
  - A normal card never pairs.
  - `answeringValue` is set during the request and cleared afterwards.

### 9. Denied card UI (Mac)
- New `Chat/LeoDeniedActionCardView.swift`, branched from `LeoChatMessageRow` when `LeoDeniedActionCard(message:)` is non-nil:
  - The header, then the reason in secondary text.
  - `ScrollView` → `Text(input)` in monospaced type, `.textSelection(.enabled)`, `lineLimit(nil)`, wrapping, with a max height of about 240 pt.
  - The existing Allow/Deny controls below.
- Closed cards use `LeoChatClosedLabel.text(for:)`. Replace the inline labels at `:165-170`.
- Failing test: `LeoChatClosedLabelRowTests`. The row text for each `closed_reason` matches LeoKit.
- Snapshot: new `macos/Tests/Leo/LeoDeniedCardSnapshots.swift`, gated like `LeoChatQuestionsCardSnapshots`.
  - Cases: open with a long multi-line input, open with a short input, used, revoked and expired.
  - Each in light and dark.
  - Open every PNG before posting.

### 10. Denied card UI (iOS)
- `ios/Leo/Chat/ChatMessageCell.swift`:
  - For a denied card, the header (`:149-150`) becomes "Auto mode blocked this", with the reason label underneath.
  - A non-editable, selectable, scrollable `UITextView` shows `input`: monospaced `UIFont.monospacedSystemFont`, `maximumNumberOfLines = 0`, height capped at about 240 pt.
  - Closed labels (`:276-281`) come from `LeoChatClosedLabel`.
- `ChatAskControls.swift` is unchanged. Its `.byTruncatingTail` (`:203`) applies only to button labels.
- Failing test first: `ios/LeoTests/ChatDeniedCardCellTests.swift`.
  - A cell configured with a 10 KB summary has the text view's text equal to the summary, with no line limit, not editable, selectable and scroll-enabled.
  - Each closed reason shows its label.
  - The UIKit snapshot follows `ios/LeoUITests/LeoQuestionsCardTests.swift`, if that suite takes card fixtures.

### 11. Settings → Machines approvals row (Mac)
- New `Settings/Overview/LeoApprovalsRow.swift` and `LeoApprovalsSettingsModel` (`@MainActor` ObservableObject):
  - Init takes `(host:, pairing:)`.
  - It shows "Approvals: Paired · <device id>" or "Not paired".
  - **Re-pair** calls `repair`, with a spinner and the error text inline.
  - **Forget token** calls `forget`.
- Add it to `LeoRemoteOverviewView` and the `LeoThisMacOverview*` view, through `LeoMachinesSettingsModel`.
- Failing tests first, `LeoApprovalsSettingsModelTests`:
  - Status text for paired and not paired.
  - Re-pair success updates the device id, and a failure shows the 503 text.
  - Forget leads to "Not paired".
- Add to the step 9 snapshot file: one paired and one not-paired row.

### 12. What's New entry (Mac)
- `WhatsNew/LeoWhatsNewRegistry.swift`: a card with id `approve-denied-actions`, symbol `checkmark.shield`, title "Approve blocked actions from Leo Chat on Mac.", a one-line body, no action, and `introducedIn: "0.41.9"` (Q3).
- Failing test: extend `LeoWhatsNewSelectionTests` or the registry test so that an upgrade from 0.41.8 shows this card.

### 13. Live E2E on an isolated leo daemon built from #380 (orchestrator gate)
- Build leo from the branch with a parseable version, so the app does not fall back to the legacy flavor:
  `go build -ldflags "-X github.com/blackpaw-studio/leo/internal/cli.Version=0.101.0" -o $S/bin/leo ./cmd/leo`
  Use a temporary clone under the scratchpad and delete it afterwards.
- Isolation follows memory `isolated-leo-daemon-recipe`:
  - `S=/private/tmp/claude-501/lp`, which keeps the socket path under 104 characters.
  - Run under `env -i`, passing only PATH, HOME=$S/home, CFFIXED_USER_HOME, TMUX_TMPDIR=$S/tmux, USER and LANG.
  - Use `leo -c $S/home/.leo/leo.yaml` from cwd `$S`.
  - Configure the web port (18471, bind 127.0.0.1, `web.enabled: true`) before spawning anything.
  - Run the foreground daemon with `leo service`.
  - Put a stub `claude` first on PATH. Spawn the agent with `leo template add --name autopilot-scratch` and `leo agent spawn autopilot-scratch`.
  - Every tmux call passes `-S`.
- Debug app:
  - A copy with bundle id `studio.blackpaw.leo.macos.debug.pair`, ad-hoc re-signed, unless Q1 needs real signing.
  - The same HOME, CFFIXED_USER_HOME and TMUX_TMPDIR.
  - Capture with Peekaboo `--capture-engine cg`. Screenshot focus before any key, and prefer clicks (memory `debug-app-keystroke-safety`).
- Scenario:
  1. Inject a denied tool call for the scratch agent through #380's hook route, using the payload from `internal/web/handlers_chat_denied_test.go` and the scratch agent token. The card shows the header, the reason and the full input.
  2. Click Allow. The spinner shows. `leo devices list` gains "Leo for Mac (…)". Settings shows "Paired · <id>". The answer lands.
  3. Replay the same tool call. The grant is used, and the card reads "Allowed: ran once".
  4. Run `leo devices revoke <id>`, then inject a second denied call and click Allow. It re-pairs automatically with a new device id, and the answer lands.
  5. Optional: stop the web listener. Re-pair in Settings shows the 503 text.
- Clean up:
  - Forget token in Settings.
  - `defaults delete studio.blackpaw.leo.macos.debug.pair`.
  - Stop the daemon and `tmux -S … kill-server`.
  - `rm -rf $S` and the leo clone.
  - Hand the PNGs to the orchestrator to post.

### 14. Integration gate
- Full LeoKit `swift test` and lint.
- Full `ios/LeoFeatures` `swift test`.
- Full Mac suite, run serially under `heavy` in the background.
- iOS `LeoTests` under `heavy`.
- Root lint.
- A fresh-context `review` dispatch. Use `review.security`, because this diff touches credentials and auth.
- Delete the DerivedData directories.

## Gotchas
- MemberImportVisibility: every Mac or iOS file that uses the new LeoKit members needs its own `import LeoKit`.
- Name collisions: LeoKit and the Mac app both declare `LeoPairingPayload` and `LeoPairingError`. New types must not add a third.
- `LeoHostStore.load()` drops every host if decoding fails. That is why the daemon id lives in its own key.
- Never log tokens. Use `privacy: .private` for device ids, and never interpolate a token into an error string.
- One re-pair per answer, at most. With the 429 limit of 5 per minute per peer, a retry loop would lock the user out.
- No defaults writes under locks and no `queue: .main` defaults observers (quit-deadlock lesson).

## Risks
- R1: `leo pair` on a remote host uses that host's `remoteLeoPath`. An old remote leo without `pair --json` fails as `.failed` with leo's message. That is acceptable; #380 already needs a new daemon there.
- R2: The bundled-helper `leo pair` must target the same daemon as the local socket. It does today, because Pair iPhone uses the same path. The E2E confirms it against the isolated daemon.

## Open questions
- Q1: macOS data-protection Keychain needs a `keychain-access-groups` or `application-identifier` entitlement, which means a provisioning profile. The Mac app has neither, so the spec's choice probably fails with -34018; step 1 confirms. The options:
  - (a) Add a Developer ID provisioning profile and the entitlement to release signing on the Ghast CI runners.
  - (b) Use the legacy login keychain, same service and account, app-scoped by its default ACL, as `LeoPluginSystemKeychain` does.
  - Recommendation: (b). It needs Evan's sign-off, because the spec names the data-protection keychain.
- Q2: The daemon labels the buttons "Approve" and "Deny", but the spec says "Allow". The plan renders the daemon's labels. Changing the wording to "Allow" would be a leo change.
- Q3: The What's New `introducedIn` value. The plan assumes 0.41.9, the release after leo-v0.41.8.
