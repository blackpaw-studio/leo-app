import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor struct LeoWhatsNewDispatchHoverTests {
    @MainActor private final class Center: LeoNotificationPosting {
        func requestAlertAuthorization() async -> Bool { true }
        func post(_ notification: LeoAttentionNotification) async {}
    }

    private static func candidates() -> [LeoWhatsNewCandidate] {
        let attention = LeoAttentionController(center: Center(), defaults: LeoInMemoryDefaults(), isLive: { _ in true })
        let cards = LeoWhatsNewRegistry.cards(attention: attention, presence: {
            LeoPresenceStatus(isToggleOn: true, permission: .allowed, isAway: false, connected: [], claimed: [], unsupported: [])
        })
        return cards.map { LeoWhatsNewCandidate(id: $0.id, introducedIn: $0.introducedIn, isSatisfied: $0.isSatisfied?() ?? false) }
    }

    @Test func anUpgradeFrom0_41_10ShowsTheDispatchCard() throws {
        let launch = LeoWhatsNewSelection.launch(
            lastSeen: LeoAppVersion("0.41.10"), install: .existing, current: try #require(LeoAppVersion("0.41.11")), cards: Self.candidates()
        )
        #expect(launch.show == ["grid-dispatch-hover"])
    }

    @Test func aFreshInstallAndAnAlreadyCurrentInstallSeeNothing() throws {
        let current = try #require(LeoAppVersion("0.41.11"))
        #expect(LeoWhatsNewSelection.launch(lastSeen: nil, install: .fresh, current: current, cards: Self.candidates()).show.isEmpty)
        #expect(LeoWhatsNewSelection.launch(lastSeen: current, install: .existing, current: current, cards: Self.candidates()).show.isEmpty)
    }
}
