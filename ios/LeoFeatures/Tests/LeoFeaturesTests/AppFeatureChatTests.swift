import ComposableArchitecture
import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

@MainActor
struct AppFeatureChatTests {
    static let zeus = AgentRef(daemonID: PairedDaemon.dionysus.id, name: "zeus")

    static func connected() -> AppFeature.State {
        var state = AppFeature.State()
        state.fleet = Fleet.State(daemons: [.dionysus])
        state.fleet.sessions[0].agents = [Agent(.make("zeus"))]
        state.fleet.sessions[0].connection = .connected
        return state
    }

    @Test func tappingAChatOpensItsThreadAndLeavesTheAgentsTabAlone() async {
        var state = Self.connected()
        state.detail = AgentDetail.State(daemon: .dionysus, agent: Agent(.make("zeus")), connection: .connected)
        state.chats.threads[Self.zeus.daemonID] = [LeoChatThread(agent: "zeus", unread: 3)]
        state.chats.unreadCounts = LeoChatUnreadCounts().seeding([LeoChatThread(agent: "zeus", unread: 3)], host: .remote(Self.zeus.daemonID))
        let store = TestStore(initialState: state) { AppFeature() }

        await store.send(\.chats.rowTapped, Self.zeus) {
            $0.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
            $0.chats.unreadCounts = LeoChatUnreadCounts()
        }
        #expect(store.state.detail?.ref == Self.zeus)
        // Selecting an agent leaves the open chat alone too.
        await store.send(.agentTapped(Self.zeus))
        #expect(store.state.chat?.ref == Self.zeus)
    }

    @Test func theDetailsChatButtonSwitchesToTheChatsTabAndKeepsTheDetail() async {
        var state = Self.connected()
        state.selectedTab = .agents
        state.detail = AgentDetail.State(daemon: .dionysus, agent: Agent(.make("zeus")), connection: .connected)
        let store = TestStore(initialState: state) { AppFeature() }
        await store.send(.detail(.chatButtonTapped)) {
            $0.selectedTab = .chats
            $0.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        }
        #expect(store.state.detail?.ref == Self.zeus)
    }

    @Test func theThreadsInfoButtonSwitchesToTheAgentsTabAndKeepsTheChat() async {
        var state = Self.connected()
        state.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        let store = TestStore(initialState: state) { AppFeature() }
        await store.send(.chat(.infoButtonTapped)) {
            $0.selectedTab = .agents
            $0.detail = AgentDetail.State(daemon: .dionysus, agent: Agent(.make("zeus")), connection: .connected)
        }
        #expect(store.state.chat?.ref == Self.zeus)
        // With the agent's detail already selected, Info only switches tabs.
        await store.send(.tabSelected(.chats)) { $0.selectedTab = .chats }
        await store.send(.chat(.infoButtonTapped)) { $0.selectedTab = .agents }
    }

    @Test func reopeningTheOpenChatChangesNothing() async {
        var state = Self.connected()
        state.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        state.chats.threads[Self.zeus.daemonID] = [LeoChatThread(agent: "zeus")]
        let store = TestStore(initialState: state) { AppFeature() }
        await store.send(\.chats.rowTapped, Self.zeus)
    }

    @Test func poppingTheChatClearsItAndParksDrafts() async throws {
        let draft = LeoChatQuestionsDraft(questions: ChatThreadQuestionsTests.questions).choosing("Swift", question: "q1")
        var state = Self.connected()
        state.detail = AgentDetail.State(daemon: .dionysus, agent: Agent(.make("zeus")), connection: .connected)
        var thread = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        thread.messages = [try ChatThreadQuestionsTests.questionsCard()]
        thread.questionsDrafts["01"] = draft
        state.chat = thread
        let store = TestStore(initialState: state) { AppFeature() }
        await store.send(.chatPopped) {
            $0.chat = nil
            $0.parkedQuestionsDrafts[Self.zeus] = ["01": draft]
        }
        // Nothing open: nothing to clear. The detail is the Agents tab's own.
        await store.send(.chatPopped)
        #expect(store.state.detail?.ref == Self.zeus)
    }

    @Test func poppingTheDetailClearsTheSelectedAgentAndLeavesTheChat() async {
        var state = Self.connected()
        state.detail = AgentDetail.State(daemon: .dionysus, agent: Agent(.make("zeus")), connection: .connected)
        state.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        let store = TestStore(initialState: state) { AppFeature() }
        await store.send(.detailPopped) { $0.detail = nil }
        await store.send(.detailPopped)
        #expect(store.state.chat?.ref == Self.zeus)
    }

    @Test func theNewChatPickerOpensTheThread() async {
        var state = Self.connected()
        state.chats.isShowingNewChat = true
        let store = TestStore(initialState: state) { AppFeature() }
        await store.send(\.chats.newChatPicked, Self.zeus) {
            $0.chats.isShowingNewChat = false
            $0.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        }
    }

    @Test func openingAChatFromElsewhereSwitchesToTheChatsTab() async {
        var state = Self.connected()
        state.selectedTab = .agents
        state.detail = AgentDetail.State(daemon: .dionysus, agent: Agent(.make("zeus")), connection: .connected)
        let store = TestStore(initialState: state) { AppFeature() }
        await store.send(.chatOpened(Self.zeus)) {
            $0.selectedTab = .chats
            $0.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        }
    }

    @Test func chatEventsReachTheListAndTheOpenThread() async {
        var state = Self.connected()
        state.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        state.chat?.isOnScreen = true
        state.fleet.isActive = true
        state.chat?.strip.userChoice = false
        let reads = LockIsolated<[String]>([])
        let store = TestStore(initialState: state) {
            AppFeature()
        } withDependencies: {
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.markRead = { _, _, id in reads.withValue { $0.append(id) } }
        }
        let message = LeoChatMessage.make("01", "hi")

        store.exhaustivity = .off(showSkippedAssertions: false) // open-asks bookkeeping also sees chat events
        await store.send(\.fleet.eventReceived, (Self.zeus.daemonID, .chat(seq: 3, .message(message))))
        await store.receive(\.chats.chatEvent) {
            $0.chats.threads[Self.zeus.daemonID] = [LeoChatThread(agent: "zeus", lastMessage: message)]
        }
        await store.receive(\.chat.chatEvent) { $0.chat?.messages = [message] }
        await store.finish()
        #expect(reads.value == ["01"])
    }

    @Test func aThreadsLoadNeverBadgesTheChatOnScreen() async {
        // A reconnect's reload can carry the daemon's count from before the
        // thread's read mark landed.
        var state = Self.connected()
        state.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        state.chat?.isOnScreen = true
        state.fleet.isActive = true
        let store = TestStore(initialState: state) { AppFeature() }
        let threads = [LeoChatThread(agent: "zeus", unread: 2), LeoChatThread(agent: "hera", unread: 1)]

        store.exhaustivity = .off(showSkippedAssertions: false) // open-asks bookkeeping also sees chat events
        await store.send(.chats(.threadsResponse(Self.zeus.daemonID, .success(threads)))) {
            $0.chats.threads[Self.zeus.daemonID] = IdentifiedArray(uniqueElements: threads)
            $0.chats.unreadCounts = LeoChatUnreadCounts().seeding([LeoChatThread(agent: "hera", unread: 1)], host: .remote(Self.zeus.daemonID))
        }
        #expect(store.state.chats.unreadTotal == 1)
    }

    @Test func anAgentMessageWhileYouViewItsChatNeverBadges() async {
        let store = Self.viewingStore()
        await store.send(.chats(.rowTapped(Self.zeus)))
        await store.send(.chat(.onScreenChanged(true)))
        #expect(store.state.isChatOnScreen(Self.zeus))
        await store.send(.fleet(.eventReceived(Self.zeus.daemonID, .chat(seq: 3, .message(.make("01", "hi"))))))
        await store.finish()
        #expect(store.state.chats.unreadTotal == 0)
    }

    @Test func aMessageThatLandsBeforeTheThreadAppearsIsReadOnceItDoes() async {
        // The push animation: the thread is open but not yet on screen.
        let store = Self.viewingStore()
        await store.send(.chats(.rowTapped(Self.zeus)))
        await store.send(\.fleet.eventReceived, (Self.zeus.daemonID, .chat(seq: 3, .message(.make("01", "hi")))))
        await store.send(.chat(.onScreenChanged(true)))
        await store.finish()
        #expect(store.state.chats.unreadTotal == 0)
    }

    @Test func aChatLeftAndReturnedToIsNotBadgedForWhatArrivedMeanwhile() async {
        let store = Self.viewingStore()
        await store.send(.chats(.rowTapped(Self.zeus)))
        await store.send(.chat(.onScreenChanged(true)))
        await store.send(.chat(.onScreenChanged(false)))
        await store.send(\.fleet.eventReceived, (Self.zeus.daemonID, .chat(seq: 3, .message(.make("01", "hi")))))
        await store.skipReceivedActions()
        #expect(store.state.chats.unreadTotal == 1)
        await store.send(.chat(.onScreenChanged(true)))
        await store.finish()
        #expect(store.state.chats.unreadTotal == 0)
    }

    @Test func aBackgroundedAppIsNotViewingItsOpenChat() async {
        let store = Self.viewingStore()
        await store.send(.chats(.rowTapped(Self.zeus)))
        await store.send(.chat(.onScreenChanged(true)))
        #expect(store.state.isChatOnScreen(Self.zeus))
        await store.send(.scenePhaseChanged(isActive: false))
        #expect(!store.state.isChatOnScreen(Self.zeus))
        await store.send(\.chats.chatEvent, (Self.zeus.daemonID, .message(.make("01", "hi")), isOpen: store.state.isChatOnScreen(Self.zeus)))
        #expect(store.state.chats.unreadTotal == 1)
        await store.send(.scenePhaseChanged(isActive: true))
        await store.skipReceivedActions()
        #expect(store.state.chats.unreadTotal == 0)
        await store.send(.scenePhaseChanged(isActive: false))
    }

    /// A foregrounded app on a connected machine with `zeus`, and a stubbed daemon.
    static func viewingStore() -> TestStoreOf<AppFeature> {
        var state = connected()
        state.fleet.isActive = true
        let store = TestStore(initialState: state) {
            AppFeature()
        } withDependencies: {
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.messages = { _, _, _ in LeoChatPage(messages: [], hasMore: false) }
            $0.chatClient.threads = { _ in [] }
            $0.chatClient.markRead = { _, _, _ in }
            $0.date.now = Date(timeIntervalSince1970: 2_000)
            $0.inboxSeenStore.save = { _ in }
            $0.pushClient = .granted
            $0.pushCleanup = .inMemory(LockIsolated([:]))
            $0.continuousClock = TestClock()
            $0.daemonClient.events = { _ in AsyncThrowingStream { _ in } }
        }
        store.exhaustivity = .off
        return store
    }

    @Test func aMessageForAnotherThreadCountsAsUnread() async {
        var state = Self.connected()
        state.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        let store = TestStore(initialState: state) { AppFeature() }
        let message = LeoChatMessage.make("01", "hi", agent: "hera")
        store.exhaustivity = .off(showSkippedAssertions: false) // open-asks bookkeeping also sees chat events
        await store.send(\.fleet.eventReceived, (Self.zeus.daemonID, .chat(seq: 3, .message(message))))
        await store.receive(\.chats.chatEvent) {
            $0.chats.threads[Self.zeus.daemonID] = [LeoChatThread(agent: "hera", lastMessage: message)]
            $0.chats.unreadCounts = LeoChatUnreadCounts().seeding([LeoChatThread(agent: "hera", unread: 1)], host: .remote(Self.zeus.daemonID))
        }
    }

    @Test func theChatsEntryLoadsThreadsAndKeepsThemFreshOnReconnect() async {
        var state = Self.connected()
        state.fleet.sessions[0].connection = .connecting
        let store = TestStore(initialState: state) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.threads = { _ in [] }
            $0.chatClient.openAsks = { _ in nil }
            $0.chatClient.seen = { _ in nil }
            $0.inboxSeenStore.load = { LeoInboxSeenState() }
            $0.inboxSeenStore.save = { _ in }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)
        // Before the Chats entry shows, a reconnect loads nothing.
        await store.send(\.fleet.connected, (Self.zeus.daemonID, nil, .none, LeoObservedState(agents: [.make("zeus")])))
        await store.send(.chatsEntryAppeared) { $0.chats.isActive = true }
        await store.receive(\.chats.threadsResponse) { $0.chats.threads[Self.zeus.daemonID] = [] }
        await store.send(\.fleet.connected, (Self.zeus.daemonID, nil, .none, LeoObservedState(agents: [.make("zeus")])))
        await store.receive(\.chats.threadsResponse) { $0.chats.threads[Self.zeus.daemonID] = [] }
    }

    @Test func aReconnectOrSequenceGapReloadsTheOpenThread() async {
        var state = Self.connected()
        state.chat = ChatThread.State(daemon: .dionysus, agent: "zeus")
        let store = TestStore(initialState: state) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.messages = { _, _, _ in LeoChatPage(messages: [], hasMore: false) }
        }
        store.exhaustivity = .off(showSkippedAssertions: false)
        await store.send(\.fleet.connected, (Self.zeus.daemonID, nil, .none, LeoObservedState(agents: [.make("zeus")])))
        await store.receive(\.chat.resync)
        await store.receive(\.chat.pageResponse.success)
        await store.send(\.fleet.sequenceGap, Self.zeus.daemonID)
        await store.receive(\.chat.resync)
        await store.receive(\.chat.pageResponse.success)
        // Another daemon's gap leaves this thread alone.
        await store.send(\.fleet.sequenceGap, "other")
        await store.finish()
    }

    @Test func aChatPushTapSwitchesToTheChatsTabAndOpensTheThread() async {
        var state = Self.connected()
        state.selectedTab = .settings
        state.hasLoadedDaemons = true
        state.chats.filter = .all
        let store = TestStore(initialState: state) { AppFeature() }
        await store.send(.chatNotificationOpened(Self.zeus)) {
            $0.selectedTab = .chats
            $0.pendingChat = nil
            $0.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        }
    }

    @Test func aTappedChatNotificationOpensTheThreadOnceTheDaemonIsKnown() async {
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.pushClient = .granted
            $0.pushCleanup = .inMemory(LockIsolated([:]))
        }
        await store.send(.chatNotificationOpened(Self.zeus)) { $0.pendingChat = Self.zeus }
        await store.send(\.fleet.daemonsLoaded, [.dionysus]) {
            $0.hasLoadedDaemons = true
            $0.fleet.sessions = [DaemonSession(daemon: .dionysus)]
            $0.push.daemons = [.dionysus]
            $0.push.hasLoadedDaemons = true
            $0.pendingChat = nil
            $0.chat = ChatThread.State(daemon: .dionysus, agent: "zeus")
        }
        await store.receive(\.push.authorizationChanged, .authorized) { $0.push.authorization = .authorized }
    }

    @Test func aChatNotificationForAForgottenDaemonIsDropped() async {
        var state = AppFeature.State()
        state.hasLoadedDaemons = true
        let store = TestStore(initialState: state) { AppFeature() }
        // Nothing is paired, so the inbox's first chip is decided too.
        await store.send(.chatNotificationOpened(Self.zeus)) { $0.chats.filter = .all }
    }

    @Test func aNotificationReplySendsToTheThread() async {
        let drafts = LockIsolated<[String]>([])
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.pairedDaemons.load = { [.dionysus] }
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.send = { connection, agent, draft in
                drafts.withValue { $0.append("\(connection.daemonID) \(agent) \(draft.text) \(draft.replyTo ?? "-")") }
                return .make("02", draft.text, direction: .inbound)
            }
        }
        let target = LeoPushTarget(daemonID: PairedDaemon.dionysus.id, agent: "zeus")
        await store.send(.chatNotificationAction(.reply(target, text: "on it", replyTo: "01")))
        await store.receive(\.chatNotificationActionFinished)
        #expect(drafts.value == ["d-dionysus zeus on it 01"])
    }

    @Test func aRetryActionResendsTheTextToTheTargetAgent() async {
        let drafts = LockIsolated<[String]>([])
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.pairedDaemons.load = { [.dionysus] }
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.send = { connection, agent, draft in
                drafts.withValue { $0.append("\(connection.daemonID) \(agent) \(draft.text) \(draft.replyTo ?? "-")") }
                return .make("02", draft.text, direction: .outbound)
            }
        }
        let target = LeoPushTarget(daemonID: PairedDaemon.dionysus.id, agent: "zeus")
        await store.send(.chatNotificationAction(.retry(target, text: "run the tests")))
        await store.receive(\.chatNotificationActionFinished)
        #expect(drafts.value == ["d-dionysus zeus run the tests -"])
    }

    @Test func aRetryThatFailsAgainPostsSendFailedWithTheSameText() async {
        struct Down: Error {}
        let failures = LockIsolated<[LeoAgentRetryPayload]>([])
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.pairedDaemons.load = { [.dionysus] }
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.send = { _, _, _ in throw Down() }
            $0.chatNotifier.sendFailed = { payload in failures.withValue { $0.append(payload) } }
        }
        let target = LeoPushTarget(daemonID: PairedDaemon.dionysus.id, agent: "zeus")
        await store.send(.chatNotificationAction(.retry(target, text: "run the tests")))
        await store.receive(\.chatNotificationActionFinished)
        #expect(failures.value == [LeoAgentRetryPayload(target: target, machine: "dionysus", text: "run the tests")])
    }

    @Test func aRetryForAnUnpairedDaemonTellsTheUserInsteadOfLoopingOnRetry() async {
        let told = LockIsolated<[String]>([])
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.pairedDaemons.load = { [] }
            $0.chatNotifier.actionFailed = { agent, reason in told.withValue { $0.append("\(agent): \(reason)") } }
        }
        await store.send(.chatNotificationAction(.retry(LeoPushTarget(daemonID: "gone", agent: "zeus"), text: "x")))
        await store.receive(\.chatNotificationActionFinished)
        #expect(told.value.count == 1)
    }

    @Test func aNotificationAnswerAnswersThePrompt() async {
        let answers = LockIsolated<[String]>([])
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.pairedDaemons.load = { [.dionysus] }
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.answer = { _, agent, id, answer in
                answers.withValue { $0.append("\(agent) \(id) \(answer.values.joined())") }
                return nil
            }
        }
        let target = LeoPushTarget(daemonID: PairedDaemon.dionysus.id, agent: "zeus")
        await store.send(.chatNotificationAction(.answer(target, messageID: "01", value: "allow")))
        await store.receive(\.chatNotificationActionFinished)
        #expect(answers.value == ["zeus 01 allow"])
    }

    @Test func aFailedNotificationActionTellsTheUser() async {
        struct Down: Error, LocalizedError { var errorDescription: String? { "offline" } }
        let told = LockIsolated<[String]>([])
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.pairedDaemons.load = { [.dionysus] }
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.answer = { _, _, _, _ in throw Down() }
            $0.chatNotifier.actionFailed = { agent, reason in told.withValue { $0.append("\(agent): \(reason)") } }
        }
        let target = LeoPushTarget(daemonID: PairedDaemon.dionysus.id, agent: "zeus")
        await store.send(.chatNotificationAction(.answer(target, messageID: "01", value: "allow")))
        await store.receive(\.chatNotificationActionFinished)
        #expect(told.value == ["zeus: offline"])
    }

    /// Answered elsewhere or expired: the notification is stale, not a failure.
    @Test func aNotificationAnswerToASettledPromptSaysNothing() async {
        let told = LockIsolated<[String]>([])
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.pairedDaemons.load = { [.dionysus] }
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.answer = { _, _, _, _ in throw LeoChatAnswerError.settled }
            $0.chatNotifier.actionFailed = { agent, reason in told.withValue { $0.append("\(agent): \(reason)") } }
        }
        let target = LeoPushTarget(daemonID: PairedDaemon.dionysus.id, agent: "zeus")
        await store.send(.chatNotificationAction(.answer(target, messageID: "01", value: "allow")))
        await store.receive(\.chatNotificationActionFinished)
        #expect(told.value.isEmpty)
    }

    @Test func aNotificationActionForAnUnpairedDaemonTellsTheUser() async {
        let told = LockIsolated<[String]>([])
        let store = TestStore(initialState: AppFeature.State()) {
            AppFeature()
        } withDependencies: {
            $0.pairedDaemons.load = { [] }
            $0.chatNotifier.actionFailed = { agent, reason in told.withValue { $0.append("\(agent): \(reason)") } }
        }
        await store.send(.chatNotificationAction(.reply(LeoPushTarget(daemonID: "gone", agent: "zeus"), text: "x", replyTo: nil)))
        await store.receive(\.chatNotificationActionFinished)
        #expect(told.value.count == 1)
    }

    @Test func theOpenThreadFollowsTheLiveAgent() async {
        var state = Self.connected()
        state.chat = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        let store = TestStore(initialState: state) { AppFeature() }
        await store.send(\.fleet.eventReceived, (Self.zeus.daemonID, .agentStopped(seq: 2, at: nil, agent: "zeus", wakeOnMessage: false))) {
            $0.fleet.sessions[0].agents[id: "zeus"]?.status = .stopped
            $0.fleet.sessions[0].agents[id: "zeus"]?.activity = .unknown
            $0.chat?.agent?.status = .stopped
            $0.chat?.agent?.activity = .unknown
            $0.chat?.strip.terminal.isAgentRunning = false
        }
    }

    @Test func showsTheBannerUnlessThatThreadIsOnScreen() {
        var state = Self.connected()
        #expect(!state.isChatOnScreen(Self.zeus))
        state.chat = ChatThread.State(daemon: .dionysus, agent: "zeus")
        #expect(!state.isChatOnScreen(Self.zeus))
        state.chat?.isOnScreen = true
        state.fleet.isActive = true
        #expect(state.isChatOnScreen(Self.zeus))
        #expect(!state.isChatOnScreen(AgentRef(daemonID: Self.zeus.daemonID, name: "hera")))
    }

    // MARK: The thread's full terminal

    private static func stateWithChatTerminal() -> AppFeature.State {
        var state = connected()
        var thread = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        thread.terminal = Terminal.State(daemon: .dionysus, agentName: "zeus", isAgentRunning: true)
        state.chat = thread
        return state
    }

    @Test func theSceneGoingToTheBackgroundReachesTheChatsTerminal() async {
        let store = TestStore(initialState: Self.stateWithChatTerminal()) { AppFeature() }
        store.exhaustivity = .off
        await store.send(.scenePhaseChanged(isActive: false))
        await store.receive(\.chat.terminal.presented.scenePhaseChanged, false) { $0.chat?.terminal?.isSceneActive = false }
    }

    @Test func theAgentStoppingReachesTheChatsTerminal() async {
        let store = TestStore(initialState: Self.stateWithChatTerminal()) { AppFeature() }
        store.exhaustivity = .off
        await store.send(\.fleet.eventReceived, (Self.zeus.daemonID, .agentStopped(seq: 2, at: nil, agent: "zeus", wakeOnMessage: false)))
        await store.receive(\.chat.terminal.presented.agentRunningChanged, false) { $0.chat?.terminal?.isAgentRunning = false }
    }

    @Test func anAgentThatFinishesWhileItsChatIsOnScreenIsNotLeftUnread() async {
        let store = Self.viewingStore()
        store.exhaustivity = .off
        await store.send(.chats(.rowTapped(Self.zeus)))
        await store.send(.chat(.onScreenChanged(true)))
        await store.send(.chats(.seenResponse(Self.zeus.daemonID, .success([:]))))
        // Once the host's open asks have loaded, so nothing is waiting unseen.
        await store.send(.chats(.openAsksResponse(Self.zeus.daemonID, .success([]))))
        let finished = LeoAttentionSignal(state: .finished, revision: 5, at: Date(timeIntervalSince1970: 1_000))
        await store.send(.fleet(.eventReceived(Self.zeus.daemonID, .agentActivity(
            seq: 4, at: nil, agent: "zeus", activity: .idle, currentAction: nil, attention: finished
        ))))
        let item = store.state.inbox.finished.first
        #expect(item?.id.name == "zeus")
        #expect(item?.isUnread == false)
    }

    @Test func aHostThatDisconnectsLosesItsOpenAsks() async {
        let ask = LeoChatMessage(id: "q", agent: "zeus", direction: .outbound, kind: .ask, text: "?", state: "open", ts: Date(timeIntervalSince1970: 1))
        var state = Self.connected()
        state.chats.openAsks.seed(host: .remote(Self.zeus.daemonID), messages: [ask], complete: true)
        state.fleet.sessions[0].connection = .offline
        let store = TestStore(initialState: state) { AppFeature() }
        store.exhaustivity = .off
        await store.send(.chats(.threadRead(Self.zeus)))
        #expect(store.state.chats.openAsks.threads.isEmpty)
    }

    @Test func openingABlockedAgentSendsNoSeenMark() async {
        let ask = LeoChatMessage(id: "q", agent: "zeus", direction: .outbound, kind: .ask, text: "?", state: "open", ts: Date(timeIntervalSince1970: 1))
        var state = Self.connected()
        state.chats.seen.seed(host: .remote(Self.zeus.daemonID), seen: [:])
        state.chats.openAsks.seed(host: .remote(Self.zeus.daemonID), messages: [ask], complete: true)
        let sent = LockIsolated<[String]>([])
        let store = TestStore(initialState: state) { AppFeature() } withDependencies: {
            $0.date.now = Date(timeIntervalSince1970: 100)
            $0.inboxSeenStore.save = { _ in }
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.markSeen = { _, agents in
                sent.withValue { $0 += agents }
                return [:]
            }
        }
        store.exhaustivity = .off

        await store.send(.chats(.rowTapped(Self.zeus)))
        await store.send(.agentTapped(Self.zeus))

        #expect(sent.value.isEmpty)
        #expect(store.state.chats.seen.hosts[.remote(Self.zeus.daemonID)] == .synced([:]))
        #expect(store.state.inbox.blocked.map(\.agent) == ["zeus"])
    }

    @Test func openingAnAgentBeforeItsHostLoadsSendsNoSeenMark() async {
        var state = Self.connected()
        state.fleet.sessions[0].agents = [Agent(name: "zeus", status: .running, attention: LeoAttentionSignal(state: .finished, revision: 3, at: Date(timeIntervalSince1970: 5)))]
        state.chats.seen.seed(host: .remote(Self.zeus.daemonID), seen: [:])
        let sent = LockIsolated<[String]>([])
        let store = TestStore(initialState: state) { AppFeature() } withDependencies: {
            $0.date.now = Date(timeIntervalSince1970: 100)
            $0.inboxSeenStore.save = { _ in }
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            $0.chatClient.markSeen = { _, agents in
                sent.withValue { $0 += agents }
                return [:]
            }
        }
        store.exhaustivity = .off

        // Its open asks have not loaded: a blocked ask could be waiting there.
        await store.send(.agentTapped(Self.zeus))

        #expect(sent.value.isEmpty)
        #expect(store.state.chats.seen.hosts[.remote(Self.zeus.daemonID)] == .synced([:]))
    }
}
