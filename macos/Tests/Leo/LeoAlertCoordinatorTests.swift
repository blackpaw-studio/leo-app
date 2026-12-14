import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Frontmost -> toast, background -> banner, looking at it -> nothing; chat
/// alerts follow the daemon's push filter.
@MainActor struct LeoAlertCoordinatorTests {
    private static let alpha = LeoAgentID(host: .remote("mars"), name: "alpha")

    private final class State {
        var isEnabled = true
        var isFrontmost = true
        var hasWindow = true
        var focused: Set<LeoAgentID> = []
        var chatVisible: Set<LeoAgentID> = []
        var live: Set<LeoHostID> = [.remote("mars")]
    }

    private let state = State()
    private let clock = LeoStepClock()
    private let center = RecordingCenter()
    private let toasts: LeoToastCenter
    private let coordinator: LeoAlertCoordinator
    private let attention: LeoAttentionController

    init() {
        let state = state
        let clock = clock
        toasts = LeoToastCenter(
            uptime: { clock.now }, sleep: { try await clock.sleep($0) }, announce: { _ in }, open: { _ in })
        let center = center
        let defaults = LeoInMemoryDefaults()
        attention = LeoAttentionController(
            center: center, defaults: defaults, isLive: { state.live.contains($0) }, showDeniedInstructions: {})
        coordinator = LeoAlertCoordinator(
            context: .init(
                isEnabled: { state.isEnabled }, isLeoFrontmost: { state.isFrontmost }, canShowToast: { state.hasWindow },
                isAgentFocused: { state.focused.contains($0) }, isChatVisible: { state.chatVisible.contains($0) },
                displayName: { $0 == Self.alpha ? "Alpha Prime" : nil }, isLive: { state.live.contains($0) }),
            toasts: toasts, attentionBanners: attention, center: center)
    }

    private func enableBanners() async { await attention.enable() }

    private func transition(
        _ state: LeoAttentionState, from: LeoAttentionState = .working, revision: Int = 1, notify: Bool = true
    ) -> LeoAttentionTransition {
        LeoAttentionTransition(id: Self.alpha, from: from, to: state, revision: revision, shouldNotify: notify)
    }

    private func message(
        _ kind: LeoChatMessage.Kind = .text, text: String = "Ready for review", direction: LeoChatMessage.Direction = .outbound,
        sender: String? = nil, id: String = "m1"
    ) -> LeoChatMessage {
        let input = kind == .ask ? try? LeoChatInput(kind: .text) : nil
        return LeoChatMessage(
            id: id, agent: "alpha", direction: direction, kind: kind, text: text, state: kind == .ask ? "open" : nil, ts: .distantPast,
            input: input, sender: sender)
    }

    private func delivery(_ signal: LeoChatFeedSignal) -> LeoChatFeedDelivery {
        LeoChatFeedDelivery(host: Self.alpha.host, signal: signal)
    }

    // MARK: Attention

    @Test func frontmostNeedsInputShowsAToastAndNoBanner() async {
        await enableBanners()
        await coordinator.attention([transition(.needsInput)], displayNames: [Self.alpha: "Alpha Prime"])
        #expect(toasts.visible.map(\.kind) == [.needsInput])
        #expect(toasts.visible.first?.title == "Alpha Prime · mars")
        #expect(toasts.visible.first?.line == "Needs your input")
        #expect(center.posted.isEmpty)
    }

    @Test func backgroundPostsABannerAndNoToast() async {
        await enableBanners()
        state.isFrontmost = false
        await coordinator.attention([transition(.finished)], displayNames: [:])
        #expect(toasts.visible.isEmpty)
        #expect(center.posted.map(\.body) == ["Finished"])
    }

    @Test func aFocusedAgentGetsNothing() async {
        await enableBanners()
        state.focused = [Self.alpha]
        await coordinator.attention([transition(.finished)], displayNames: [:])
        #expect(toasts.visible.isEmpty)
        #expect(center.posted.isEmpty)
    }

    @Test func anErroredAgentShowsAnErrorToast() async {
        await enableBanners()
        await coordinator.attention([transition(.errored)], displayNames: [:])
        #expect(toasts.visible.map(\.kind) == [.errored])
        #expect(toasts.visible.first?.line == "Error")
    }

    @Test func transitionsTheReducerDidNotMarkGetNothing() async {
        await enableBanners()
        await coordinator.attention([transition(.finished, notify: false), transition(.working)], displayNames: [:])
        #expect(toasts.visible.isEmpty)
        #expect(center.posted.isEmpty)
    }

    @Test func frontmostWithNoVisibleWindowFallsBackToABanner() async {
        await enableBanners()
        state.hasWindow = false
        await coordinator.attention([transition(.finished)], displayNames: [:])
        #expect(toasts.visible.isEmpty)
        #expect(center.posted.count == 1)
    }

    @Test func notificationsOffMeansNothingAnywhere() async {
        await attention.enable()
        attention.disable()
        state.isEnabled = false
        await coordinator.attention([transition(.finished)], displayNames: [:])
        await coordinator.chat(delivery(.event(.message(message()))))
        #expect(toasts.visible.isEmpty)
        #expect(center.posted.isEmpty)
    }

    // MARK: A needs-input toast that no longer applies

    @Test func aNeedsInputToastGoesWhenTheAgentResumes() async {
        await coordinator.attention([transition(.needsInput)], displayNames: [:])
        await coordinator.attention([transition(.working, from: .needsInput, revision: 2, notify: false)], displayNames: [:])
        #expect(toasts.visible.isEmpty)
    }

    @Test func aNeedsInputToastIsReplacedWhenTheAgentFinishesOrErrors() async {
        for end in [LeoAttentionState.finished, .errored] {
            await coordinator.attention([transition(.needsInput)], displayNames: [:])
            await coordinator.attention([transition(end, from: .needsInput, revision: 2)], displayNames: [:])
            #expect(toasts.visible.map(\.kind) == [end == .finished ? .finished : .errored])
            toasts.dismiss(target: .agent(Self.alpha))
        }
    }

    @Test func theToastGoesEvenWhenTheAgentIsFocusedOrNotificationsAreOff() async {
        await coordinator.attention([transition(.needsInput)], displayNames: [:])
        state.isEnabled = false
        state.focused = [Self.alpha]
        await coordinator.attention([transition(.working, from: .needsInput, revision: 2, notify: false)], displayNames: [:])
        #expect(toasts.visible.isEmpty)
    }

    @Test func aFinishedToastSurvivesTheAgentWorkingAgain() async {
        await coordinator.attention([transition(.finished)], displayNames: [:])
        await coordinator.attention([transition(.working, from: .finished, revision: 2, notify: false)], displayNames: [:])
        #expect(toasts.visible.map(\.kind) == [.finished])
    }

    @Test func aNewRevisionOfTheSamePromptKeepsItsToast() async {
        await coordinator.attention([transition(.needsInput)], displayNames: [:])
        await coordinator.attention([transition(.needsInput, from: .needsInput, revision: 2, notify: false)], displayNames: [:])
        #expect(toasts.visible.map(\.kind) == [.needsInput])
    }

    @Test func anotherAgentsNeedsInputToastStays() async {
        let beta = LeoAgentID(host: Self.alpha.host, name: "beta")
        await coordinator.attention([transition(.needsInput)], displayNames: [:])
        await coordinator.attention(
            [LeoAttentionTransition(id: beta, from: .needsInput, to: .working, revision: 2, shouldNotify: false)], displayNames: [:])
        #expect(toasts.visible.map(\.target) == [.agent(Self.alpha)])
    }

    @Test func aBaselineDropsTheNeedsInputToastOfAnAgentNoLongerWaiting() async {
        let beta = LeoAgentID(host: Self.alpha.host, name: "beta")
        await coordinator.attention([transition(.needsInput)], displayNames: [:])
        await coordinator.attention(
            [LeoAttentionTransition(id: beta, from: .working, to: .needsInput, revision: 1, shouldNotify: true)], displayNames: [:])
        coordinator.baselineApplied(host: Self.alpha.host, waiting: ["beta"])
        #expect(toasts.visible.map(\.target) == [.agent(beta)])
    }

    @Test func aDeletedAgentLosesItsAgentAndChatToasts() async {
        let beta = LeoAgentID(host: Self.alpha.host, name: "beta")
        await coordinator.attention([transition(.needsInput)], displayNames: [:])
        await coordinator.chat(delivery(.event(.message(message()))))
        await coordinator.attention(
            [LeoAttentionTransition(id: beta, from: .working, to: .needsInput, revision: 1, shouldNotify: true)], displayNames: [:])
        coordinator.agentsListed(host: Self.alpha.host, names: ["beta"])
        #expect(toasts.visible.map(\.target) == [.agent(beta)])
    }

    // MARK: Chat

    @Test func aChatMessageWhileFrontmostShowsAChatToastWithItsFirstLine() async {
        await enableBanners()
        await coordinator.chat(delivery(.event(.message(message(text: "**Done** with the migration\nmore detail below")))))
        #expect(toasts.visible.map(\.kind) == [.chat])
        #expect(toasts.visible.first?.target == .chat(Self.alpha))
        #expect(toasts.visible.first?.title == "Alpha Prime · mars")
        #expect(toasts.visible.first?.line == "Done with the migration")
        #expect(center.posted.isEmpty)
    }

    @Test func aChatAskWhileTheThreadIsVisibleGetsNothing() async {
        await enableBanners()
        state.chatVisible = [Self.alpha]
        await coordinator.chat(delivery(.event(.message(message(.ask, text: "Which branch?")))))
        #expect(toasts.visible.isEmpty)
        #expect(center.posted.isEmpty)
    }

    @Test func aChatAskInTheBackgroundPostsAChatBannerThatRoutesBack() async throws {
        await enableBanners()
        state.isFrontmost = false
        await coordinator.chat(delivery(.event(.message(message(.ask, text: "Which branch?\nsecond line")))))
        let banner = try #require(center.posted.first)
        #expect(banner.title == "Alpha Prime · mars")
        #expect(banner.body == "Which branch?")
        #expect(LeoChatNotification.agent(fromUserInfo: banner.userInfo) == Self.alpha)
        #expect(LeoAttentionNotification.agent(fromUserInfo: banner.userInfo) == nil)
        let local = LeoAgentID(host: .local, name: "b")
        let localBanner = LeoChatNotification.make(for: local, displayName: nil, messageID: "x", line: "hi")
        #expect(LeoChatNotification.agent(fromUserInfo: localBanner.userInfo) == local)
    }

    @Test func updatesResyncsAndNonAlertMessagesGetNothing() async {
        await enableBanners()
        let quiet: [LeoChatFeedSignal] = [
            .event(.updated(message())), .resync, .agentSeen(agent: "alpha", seenAt: .distantPast),
            .event(.message(message(.permission))), .event(.message(message(.system))),
            .event(.message(message(direction: .inbound))),
        ]
        for signal in quiet { await coordinator.chat(delivery(signal)) }
        #expect(toasts.visible.isEmpty)
        #expect(center.posted.isEmpty)
    }

    @Test func aClientPostInTheBackgroundGivesABannerPrefixedWithTheClient() async throws {
        await enableBanners()
        state.isFrontmost = false
        await coordinator.chat(delivery(.event(.message(message(text: "Deploy finished", sender: "client:laptop")))))
        let banner = try #require(center.posted.first)
        #expect(banner.body == "laptop: Deploy finished")
        #expect(toasts.visible.isEmpty)
    }

    @Test func aClientPostWhileFrontmostShowsAPrefixedToast() async {
        await enableBanners()
        await coordinator.chat(delivery(.event(.message(message(text: "Deploy finished", sender: "client:laptop")))))
        #expect(toasts.visible.first?.line == "laptop: Deploy finished")
    }

    @Test func aFileWithNoTextGetsAStockLine() {
        #expect(LeoAlertCoordinator.line(for: message(.file, text: "")) == "Sent a file")
        #expect(LeoAlertCoordinator.line(for: message(.voice, text: "")) == "Sent a voice message")
    }

    @Test func aLongLineIsCut() {
        let line = LeoAlertCoordinator.line(for: message(text: String(repeating: "a", count: 500)))
        #expect(line.count == LeoAlertCoordinator.chatLineLimit + 1)
    }

    // MARK: Looking at it

    @Test func focusingAnAgentClearsItsToastEvenWhenItWaits() async {
        await enableBanners()
        await coordinator.attention([transition(.needsInput)], displayNames: [:])
        coordinator.agentFocused(Self.alpha)
        #expect(toasts.visible.isEmpty)
    }

    @Test func openingAChatClearsItsToast() async {
        await enableBanners()
        await coordinator.chat(delivery(.event(.message(message()))))
        coordinator.chatOpened(Self.alpha)
        #expect(toasts.visible.isEmpty)
    }

    @Test func aBannerDeliveredWithAWindowToShowItsToastIsSuppressed() {
        #expect(!coordinator.shouldPresentBanner())
        state.hasWindow = false
        #expect(coordinator.shouldPresentBanner())
    }
}

@MainActor private final class RecordingCenter: LeoNotificationPosting {
    private(set) var posted: [LeoAttentionNotification] = []
    func requestAlertAuthorization() async -> Bool { true }
    func post(_ notification: LeoAttentionNotification) async { posted.append(notification) }
}
