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
                isSatisfied: nil)
        ]
    }
}
