import Foundation
import Testing

@testable import LeoKit

@Suite("LeoAlertRouting")
struct LeoAlertRoutingTests {
    private func route(frontmost: Bool, window: Bool = true, focused: Bool = false) -> LeoAlertRoute {
        LeoAlertRouting.route(isLeoFrontmost: frontmost, hasVisibleLeoWindow: window, isTargetFocusedAndVisible: focused)
    }

    @Test func frontmostWithAVisibleWindowToasts() {
        #expect(route(frontmost: true) == .toast)
    }

    @Test func backgroundBanners() {
        #expect(route(frontmost: false) == .banner)
    }

    @Test func focusedTargetGetsNothingWhicheverWayLeoIsShown() {
        #expect(route(frontmost: true, focused: true) == .none)
        #expect(route(frontmost: false, focused: true) == .none)
        #expect(route(frontmost: true, window: false, focused: true) == .none)
    }

    @Test func frontmostWithNoVisibleWindowBanners() {
        #expect(route(frontmost: true, window: false) == .banner)
    }

    private func message(
        _ kind: LeoChatMessage.Kind, direction: LeoChatMessage.Direction = .outbound, sender: String? = nil
    ) -> LeoChatMessage {
        LeoChatMessage(id: "1", agent: "a", direction: direction, kind: kind, text: "hi", ts: .distantPast, sender: sender)
    }

    @Test(arguments: [
        (LeoChatMessage.Kind.text, true), (.ask, true), (.file, true), (.task, true), (.voice, true), (.unknown, true),
        (.system, false), (.permission, false),
    ])
    func chatKindsThatAlert(kind: LeoChatMessage.Kind, alerts: Bool) {
        #expect(LeoAlertRouting.chatAlertWorthy(message(kind)) == alerts)
    }

    @Test func yourOwnMessagesNeverAlert() {
        #expect(!LeoAlertRouting.chatAlertWorthy(message(.text, direction: .inbound)))
    }

    @Test func clientPostsNeverAlert() {
        #expect(!LeoAlertRouting.chatAlertWorthy(message(.text, sender: "client:laptop")))
    }

    @Test func autoOpenIgnoresTheSenderClause() {
        #expect(LeoAlertRouting.isAgentChatMessage(message(.text, sender: "client:laptop")))
        #expect(!LeoAlertRouting.isAgentChatMessage(message(.system)))
    }

    @Test func attentionStatesMapToToastKinds() {
        func kind(_ state: LeoAttentionState) -> LeoToast.Kind? {
            LeoAttentionTransition(
                id: LeoAgentID(host: .local, name: "a"), from: .working, to: state, revision: 1, shouldNotify: true
            ).toastKind
        }
        #expect(kind(.needsInput) == .needsInput)
        #expect(kind(.finished) == .finished)
        #expect(kind(.errored) == .errored)
        #expect(kind(.working) == nil)
        #expect(kind(.unknown) == nil)
    }
}
