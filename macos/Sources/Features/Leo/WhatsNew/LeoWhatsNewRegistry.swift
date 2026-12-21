import LeoKit

/// Every card What's New can show, newest last. Add one when a release ships a
/// feature worth introducing; `introducedIn` must be that release's version.
enum LeoWhatsNewRegistry {
    @MainActor static func cards(attention: LeoAttentionController, presence: @escaping @MainActor () -> LeoPresenceStatus) -> [LeoWhatsNewCard] {
        [
            LeoWhatsNewCard(
                id: "phone-pushes-held",
                // swiftlint:disable:next force_unwrapping
                introducedIn: LeoAppVersion("0.41.4")!,
                symbol: "iphone.slash",
                title: "Your phone stays quiet while you're at your Mac",
                body: "When you're active here, Leo holds pushes to the iPhone app and shows alerts on the Mac instead. Needs Mac alerts on.",
                action: LeoWhatsNewCard.Action(label: "Turn On Mac Alerts", run: { await attention.enable() }),
                isSatisfied: { attention.isEnabled && presence().permission == .allowed }),
            LeoWhatsNewCard(
                id: "live-terminal-in-chat",
                // swiftlint:disable:next force_unwrapping
                introducedIn: LeoAppVersion("0.41.5")!,
                symbol: "terminal",
                title: "Live terminal in chat",
                body: "See what an agent is doing while the chat covers its terminal. Settings ▸ General.",
                action: nil,
                isSatisfied: nil),
            LeoWhatsNewCard(
                id: "section-hide-stopped",
                // swiftlint:disable:next force_unwrapping
                introducedIn: LeoAppVersion("0.41.5")!,
                symbol: "eye.slash",
                title: "Hide stopped agents per section",
                body: "Right-click a section header and turn on Hide Stopped. A dim \"N stopped\" row at the bottom brings them back. Needs leo 0.98 or newer on the machine.",
                action: nil,
                isSatisfied: nil),
            LeoWhatsNewCard(
                id: "turn-diff-undo",
                // The version this ships in; check it against the tag at release.
                // swiftlint:disable:next force_unwrapping
                introducedIn: LeoAppVersion("0.41.9")!,
                symbol: "arrow.uturn.backward.circle",
                title: "See and undo what a turn changed",
                body: "In Changes, the Compare menu lists an agent's recent turns. Open one to read its diff, and Undo Turn to put the files back. Needs a leo with turn snapshots.",
                action: nil,
                isSatisfied: nil),
            LeoWhatsNewCard(
                id: "approve-denied-actions",
                // swiftlint:disable:next force_unwrapping
                introducedIn: LeoAppVersion("0.41.10")!,
                symbol: "checkmark.shield",
                title: "Approve blocked actions from Leo Chat on Mac.",
                body: "When auto mode blocks an agent's action, its card now has Approve and Deny. The first approval pairs this Mac with the daemon; Settings ▸ Machines shows and resets it.",
                action: nil,
                isSatisfied: nil)
        ]
    }
}
