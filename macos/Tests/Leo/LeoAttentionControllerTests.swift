import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Background-agent notifications: opt-in via Agents ▸ Agent Notifications…,
/// `.alert` requested only on explicit enable, one notification per
/// (host, agent, revision), and only for transitions the reducer marked.
@MainActor struct LeoAttentionControllerTests {
    private static let alpha = LeoAgentRow.ID(host: .remote("mars"), name: "alpha")
    private let machines = LiveMachines()

    @Test func notificationContentNamesAgentAndHostWithoutTerminalText() throws {
        let finished = try #require(LeoAttentionNotification(transition(.finished, revision: 3)))
        #expect(finished.title == "alpha · mars")
        #expect(finished.body == "Finished")
        #expect(finished.identifier == "studio.blackpaw.leo.attention.remote.mars.alpha.-.3")
        let scoped = try #require(LeoAttentionNotification(transition(.finished, revision: 3, bootID: "b1")))
        #expect(scoped.identifier == "studio.blackpaw.leo.attention.remote.mars.alpha.b1.3")

        let local = LeoAgentRow.ID(host: .local, name: "beta")
        let input = try #require(LeoAttentionNotification(transition(.needsInput, revision: 1, id: local)))
        #expect(input.title == "beta · localhost")
        #expect(input.body == "Needs your input")
    }

    @Test func titleShowsTheDisplayNameWhileIdentityStaysOnTheRawName() throws {
        let notification = try #require(LeoAttentionNotification(transition(.finished, revision: 3), displayName: "Alpha Prime"))
        #expect(notification.title == "Alpha Prime · mars")
        #expect(notification.identifier == "studio.blackpaw.leo.attention.remote.mars.alpha.-.3")
        #expect(LeoAttentionNotification.agent(fromUserInfo: notification.userInfo) == Self.alpha)

        let handoff = LeoAttentionNotification(handoffFrom: Self.alpha, displayName: "Alpha Prime", requestID: "r1", message: "help")
        #expect(handoff.title == "Alpha Prime · mars")
        #expect(handoff.identifier.contains(".alpha.r1"))
    }

    @Test func controllerPostsTheDisplayNameItWasGiven() async throws {
        let (controller, center) = makeController()
        await controller.enable()
        await controller.handle([transition(.finished, revision: 1)], displayNames: [Self.alpha: "Alpha Prime"])
        #expect(center.posted.map(\.title) == ["Alpha Prime · mars"])
    }

    @Test func onlyTransitionsMarkedShouldNotifyBecomeNotifications() {
        #expect(LeoAttentionNotification(transition(.finished, revision: 1, notify: false)) == nil)
        #expect(LeoAttentionNotification(transition(.errored, revision: 1, notify: false)) == nil)
        #expect(LeoAttentionNotification(transition(.working, revision: 1, notify: true)) == nil)
    }

    @Test func anErroredAgentNotifiesWithAnErrorBody() throws {
        let errored = try #require(LeoAttentionNotification(transition(.errored, revision: 2)))
        #expect(errored.title == "alpha · mars")
        #expect(errored.body == "Error")
    }

    @Test func userInfoRoundTripsTheAgent() throws {
        let notification = try #require(LeoAttentionNotification(transition(.finished, revision: 3)))
        #expect(LeoAttentionNotification.agent(fromUserInfo: notification.userInfo) == Self.alpha)
        let local = try #require(LeoAttentionNotification(transition(.finished, revision: 3, id: .init(host: .local, name: "b"))))
        #expect(LeoAttentionNotification.agent(fromUserInfo: local.userInfo) == .init(host: .local, name: "b"))
        #expect(LeoAttentionNotification.agent(fromUserInfo: ["surface": "x"]) == nil)
    }

    @Test func disabledByDefaultAndPostsNothing() async {
        let (controller, center) = makeController()

        await controller.handle([transition(.finished, revision: 1)])

        #expect(!controller.isEnabled)
        #expect(center.posted.isEmpty)
        #expect(center.authorizationRequests == 0)
    }

    @Test func toggleChangesNotifyTheObserver() async {
        let (controller, _) = makeController()
        var changes = 0
        controller.onEnabledChange = { changes += 1 }

        await controller.enable()
        #expect(changes == 1)
        controller.disable()
        #expect(changes == 2)
    }

    @Test func enablingRequestsAlertAuthorizationThenPostsLiveTransitionsOnce() async {
        let (controller, center) = makeController()

        await controller.enable()
        await controller.handle([transition(.finished, revision: 1), transition(.working, revision: 1, notify: false)])
        await controller.handle([transition(.finished, revision: 1)])
        await controller.handle([transition(.needsInput, revision: 2)])

        #expect(center.authorizationRequests == 1)
        #expect(controller.isEnabled)
        #expect(center.posted.map(\.body) == ["Finished", "Needs your input"])
    }

    @Test func daemonRestartPostsRevisionsThatRepeatPreRestartOnes() async {
        let (controller, center) = makeController()
        await controller.enable()

        await controller.handle([transition(.finished, revision: 1, bootID: "b1")])
        await controller.handle([transition(.finished, revision: 1, bootID: "b2")])

        #expect(center.posted.count == 2)
    }

    @Test func remembersTheLatestPostPerAgentOnEveryLiveMachine() async {
        let (controller, _) = makeController()
        await controller.enable()

        for revision in 1...50 { await controller.handle([transition(.finished, revision: revision)]) }
        #expect(controller.rememberedPostCount == 1)

        machines.live.insert(.local)
        await controller.handle([transition(.finished, revision: 1, id: .init(host: .local, name: "beta"))])
        #expect(controller.rememberedPostCount == 2, "each live machine keeps its own entries")

        machines.live.remove(.remote("mars"))
        await controller.handle([transition(.finished, revision: 2, id: .init(host: .local, name: "beta"))])
        #expect(controller.rememberedPostCount == 1, "a machine that left prunes its entries")
    }

    /// Inventory row 3: two machines posting in turn must not make either
    /// forget what it already posted.
    @Test func eachMachinePostsATransitionOnceWhenTheirBatchesInterleave() async {
        let (controller, center) = makeController()
        await controller.enable()
        machines.live.insert(.local)
        let beta = LeoAgentRow.ID(host: .local, name: "beta")

        await controller.handle([transition(.finished, revision: 1)])
        await controller.handle([transition(.finished, revision: 1, id: beta)])
        await controller.handle([transition(.finished, revision: 1)])
        await controller.handle([transition(.finished, revision: 1, id: beta)])

        #expect(center.posted.map(\.title) == ["alpha · mars", "beta · localhost"])
    }

    @Test func aLateBatchFromAMachineThatIsNoLongerLiveIsDropped() async {
        let (controller, center) = makeController()
        await controller.enable()
        machines.live = [.local]
        let beta = LeoAgentRow.ID(host: .local, name: "beta")
        await controller.handle([transition(.finished, revision: 3, id: beta)])

        await controller.handle([transition(.finished, revision: 1)])
        await controller.handle([transition(.finished, revision: 3, id: beta)])

        #expect(center.posted.map(\.title) == ["beta · localhost"], "mars' batch posts nothing and keeps beta's record")
    }

    @Test func deniedAuthorizationStaysOffAndReportsItWithoutAnAlert() async {
        let (controller, center) = makeController(granted: false)

        let first = await controller.enable()
        let second = await controller.enable()
        await controller.handle([transition(.finished, revision: 1)])

        #expect(!first && !second, "the pane springs the toggle back from the result")
        #expect(!controller.isEnabled)
        #expect(center.posted.isEmpty)
    }

    @Test func grantedAuthorizationTurnsItOnAndReportsIt() async {
        let (controller, _) = makeController(granted: true)

        let granted = await controller.enable()

        #expect(granted)
        #expect(controller.isEnabled)
    }

    @Test func enabledStatePersistsAndCanBeTurnedOff() async {
        let defaults = freshDefaults()
        let (controller, _) = makeController(defaults: defaults)
        await controller.enable()
        let (reloaded, center) = makeController(defaults: defaults)
        #expect(reloaded.isEnabled)

        reloaded.disable()
        await reloaded.handle([transition(.finished, revision: 1)])

        #expect(!reloaded.isEnabled)
        #expect(center.posted.isEmpty)
        #expect(!controller.isEnabled, "reads through to defaults")
    }

    @Test func notificationBodyNamesTheReasonKindAndToolButNeverDetail() throws {
        let permission = LeoAttentionReason(kind: .permission, tool: "Bash", detail: "rm -rf /secret")
        let body = try #require(LeoAttentionNotification(transition(.needsInput, revision: 1, reason: permission))).body
        #expect(body == "Needs permission to use Bash")
        let question = LeoAttentionReason(kind: .question)
        #expect(LeoAttentionNotification(transition(.needsInput, revision: 2, reason: question))?.body == "Has a question for you")
        let elicitation = LeoAttentionReason(kind: .elicitation)
        #expect(LeoAttentionNotification(transition(.needsInput, revision: 3, reason: elicitation))?.body == "Requesting input")
        #expect(LeoAttentionNotification(transition(.needsInput, revision: 4))?.body == "Needs your input")
        #expect(LeoAttentionNotification(transition(.finished, revision: 5, reason: permission))?.body == "Finished")
    }

    private func transition(
        _ state: LeoAttentionState, revision: Int, notify: Bool = true, id: LeoAgentRow.ID = alpha,
        bootID: String? = nil, reason: LeoAttentionReason? = nil
    ) -> LeoAttentionTransition {
        LeoAttentionTransition(
            id: id, from: .working, to: state, revision: revision, shouldNotify: notify, bootID: bootID, reason: reason
        )
    }

    private func freshDefaults() -> UserDefaults {
        LeoInMemoryDefaults()
    }

    private func makeController(
        granted: Bool = true, defaults: UserDefaults? = nil
    ) -> (LeoAttentionController, FakeNotificationCenter) {
        let center = FakeNotificationCenter(granted: granted)
        let controller = LeoAttentionController(
            center: center, defaults: defaults ?? freshDefaults(), isLive: { [machines] in machines.live.contains($0) }
        )
        return (controller, center)
    }
}

@MainActor private final class FakeNotificationCenter: LeoNotificationPosting {
    let granted: Bool
    private(set) var authorizationRequests = 0
    private(set) var posted: [LeoAttentionNotification] = []
    init(granted: Bool) { self.granted = granted }
    func requestAlertAuthorization() async -> Bool {
        authorizationRequests += 1
        return granted
    }
    func post(_ notification: LeoAttentionNotification) async { posted.append(notification) }
}

@MainActor private final class LiveMachines {
    var live: Set<LeoHostID> = [.remote("mars")]
}

/// `willPresent` suppresses a Leo banner only when a toast covered it: the
/// routed attention and chat ones. Handoff and task-finish banners have no toast.
@MainActor struct LeoNotificationKindTests {
    private static let alpha = LeoAgentRow.ID(host: .remote("mars"), name: "alpha")

    @Test func attentionAndChatBannersAreRouted() throws {
        let attention = try #require(LeoAttentionNotification(
            LeoAttentionTransition(id: Self.alpha, from: .working, to: .finished, revision: 1, shouldNotify: true)))
        let chat = LeoChatNotification.make(for: Self.alpha, displayName: nil, messageID: "m1", line: "hi")
        #expect(LeoNotificationKind(identifier: attention.identifier, userInfo: attention.userInfo) == .routed)
        #expect(LeoNotificationKind(identifier: chat.identifier, userInfo: chat.userInfo) == .routed)
    }

    @Test func handoffAndTaskFinishBannersKeepTheirOldBehavior() {
        let handoff = LeoAttentionNotification(handoffFrom: Self.alpha, requestID: "r1", message: "help")
        #expect(LeoNotificationKind(identifier: handoff.identifier, userInfo: handoff.userInfo) == .unrouted)
        let task = LeoAgentTask(
            id: "t1", title: "Build", state: .succeeded, startedAt: Date(timeIntervalSince1970: 0),
            endedAt: Date(timeIntervalSince1970: 60), revision: 2)
        let finish = LeoAttentionNotification(taskFinish: LeoTaskFinish(agent: "alpha", task: task), host: .remote("mars"))
        #expect(finish.map { LeoNotificationKind(identifier: $0.identifier, userInfo: $0.userInfo) } == .unrouted)
    }

    @Test func otherNotificationsAreNotLeos() {
        #expect(LeoNotificationKind(identifier: "ghostty.surface.1", userInfo: ["surface": "x"]) == .other)
    }
}
