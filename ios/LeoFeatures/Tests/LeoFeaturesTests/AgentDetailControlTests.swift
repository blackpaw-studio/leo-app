import ComposableArchitecture
import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

/// B-496: the prompt box, Compact, Clear and Interrupt on the iOS agent detail.
@MainActor
struct AgentDetailControlTests {
    static func state(
        status: LeoAgentStatus = .running, activity: LeoActivity = .working, supportsControl: Bool = true, draft: String = ""
    ) -> AgentDetail.State {
        var state = AgentDetail.State(
            daemon: .dionysus, agent: Agent(.make("zeus", status: status, activity: activity)), connection: .connected
        )
        state.control.supportsControl = supportsControl
        state.control.draft = draft
        return state
    }

    static func store(
        _ state: AgentDetail.State, _ configure: @escaping (inout DependencyValues) -> Void = { _ in }
    ) -> TestStoreOf<AgentDetail> {
        TestStore(initialState: state) {
            AgentDetail()
        } withDependencies: {
            $0.secrets.load = { _ in DaemonSecrets(token: "t") }
            configure(&$0)
        }
    }

    static func interrupt(_ store: TestStoreOf<AgentDetail>) async {
        await store.send(.interruptButtonTapped) { $0.confirmation = AgentDetail.confirmation(for: .interrupt, agent: "zeus") }
        await store.send(.confirmation(.presented(.perform(.interrupt)))) {
            $0.confirmation = nil
            $0.inFlight = .interrupt
        }
    }

    nonisolated static let forbidden = LeoDaemonError.daemon(code: "forbidden", message: "operator token required", matches: [])

    @Test func sendPostsDraftAndClearsItOnSuccess() async {
        let sent = LockIsolated<[String]>([])
        let store = Self.store(Self.state(draft: "  hi there ")) {
            $0.daemonClient.sendMessage = { _, agent, text in
                sent.withValue { $0.append("\(agent): \(text)") }
                return .delivered(transport: "tmux")
            }
        }
        await store.send(.sendTapped) { $0.control.isSending = true }
        await store.receive(\.messageFinished) {
            $0.control.isSending = false
            $0.control.draft = ""
            $0.control.feedback = .notice(LeoControlCopy.notice(for: .delivered(transport: "tmux")))
        }
        #expect(sent.value == ["zeus: hi there"])
    }

    @Test func queuedDeliveryIsANoticeNotAnError() async {
        let store = Self.store(Self.state(draft: "hi")) { $0.daemonClient.sendMessage = { _, _, _ in .queued } }
        await store.send(.sendTapped) { $0.control.isSending = true }
        await store.receive(\.messageFinished) {
            $0.control.isSending = false
            $0.control.draft = ""
            $0.control.feedback = .notice(LeoControlCopy.notice(for: .queued))
        }
    }

    @Test func sendFailureKeepsDraftWithInlineError() async {
        let store = Self.store(Self.state(draft: "hi")) {
            $0.daemonClient.sendMessage = { _, _, _ in
                throw LeoDaemonError.daemon(code: "too_large", message: "message too large", matches: [])
            }
        }
        await store.send(.sendTapped) { $0.control.isSending = true }
        await store.receive(\.messageFinished) {
            $0.control.isSending = false
            $0.control.feedback = .error("message too large")
        }
        #expect(store.state.alert == nil)
        #expect(store.state.control.draft == "hi")
    }

    @Test func blankDraftDoesNotSend() async {
        let store = Self.store(Self.state(draft: " \n ")) {
            $0.daemonClient.sendMessage = { _, _, _ in
                Issue.record("a blank draft was sent")
                return .queued
            }
        }
        await store.send(.sendTapped)
    }

    @Test func editingTheDraftClearsStaleFeedback() async {
        var state = Self.state()
        state.control.feedback = .notice("Sent.")
        let store = Self.store(state)
        await store.send(.draftChanged("next")) {
            $0.control.draft = "next"
            $0.control.feedback = nil
        }
    }

    @Test func forbiddenShowsInlineErrorAndDisablesControls() async {
        let store = Self.store(Self.state(draft: "hi")) { $0.daemonClient.sendMessage = { _, _, _ in throw Self.forbidden } }
        await store.send(.sendTapped) { $0.control.isSending = true }
        await store.receive(\.messageFinished) {
            $0.control.isSending = false
            $0.control.isDenied = true
            $0.control.feedback = .error(LeoControlCopy.deniedMessage)
        }
        #expect(store.state.alert == nil)
        #expect(store.state.controlAvailability == .none)
        #expect(!store.state.canInterrupt)
        #expect(!store.state.canSend)
        await store.send(.sendTapped)
        await store.send(.compactButtonTapped)
        await store.send(.clearButtonTapped)
        await store.send(.interruptButtonTapped)
    }

    @Test(arguments: ["compact", "interrupt"])
    func aDeniedVerbDisablesEverythingElseToo(verb: String) async {
        let store = Self.store(Self.state()) { $0.daemonClient.perform = { _, _, _ in throw Self.forbidden } }
        if verb == "compact" {
            await store.send(.compactButtonTapped) { $0.inFlight = .compact }
        } else {
            await Self.interrupt(store)
        }
        await store.receive(\.commandFinished) {
            $0.inFlight = nil
            $0.control.isDenied = true
            $0.control.feedback = .error(LeoControlCopy.deniedMessage)
        }
        #expect(store.state.alert == nil)
        #expect(store.state.controlAvailability == .none)
    }

    @Test func retryClearsDenial() async {
        var state = Self.state()
        state.control.isDenied = true
        state.control.feedback = .error(LeoControlCopy.deniedMessage)
        let store = Self.store(state)
        await store.send(.retryButtonTapped) {
            $0.control.isDenied = false
            $0.control.feedback = nil
        }
        #expect(store.state.controlAvailability.canCompact)
    }

    @Test func clearConfirmsThenPosts() async {
        let performed = LockIsolated<[AgentCommand]>([])
        let store = Self.store(Self.state()) { $0.daemonClient.perform = { _, _, command in performed.withValue { $0.append(command) } } }
        await store.send(.clearButtonTapped) {
            $0.confirmation = AgentDetail.confirmation(for: .clear, agent: "zeus")
        }
        #expect(performed.value.isEmpty)
        await store.send(.confirmation(.presented(.perform(.clear)))) {
            $0.confirmation = nil
            $0.inFlight = .clear
        }
        await store.receive(\.commandFinished) {
            $0.inFlight = nil
            $0.control.feedback = .notice(LeoControlCopy.completedNotice(.clear))
        }
        #expect(performed.value == [.clear])
    }

    @Test func clearIsSkippedWhenTheTokenWasDeniedWhileTheConfirmationWasUp() async {
        var state = Self.state()
        state.confirmation = AgentDetail.confirmation(for: .clear, agent: "zeus")
        state.control.isDenied = true
        let store = Self.store(state) { $0.daemonClient.perform = { _, _, _ in Issue.record("Clear ran after a denial") } }
        await store.send(.confirmation(.presented(.perform(.clear)))) {
            $0.confirmation = nil
            $0.control.feedback = .error(LeoControlCopy.deniedMessage)
        }
    }

    @Test func compactPostsWithoutConfirmation() async {
        let performed = LockIsolated<[AgentCommand]>([])
        let store = Self.store(Self.state()) { $0.daemonClient.perform = { _, _, command in performed.withValue { $0.append(command) } } }
        await store.send(.compactButtonTapped) { $0.inFlight = .compact }
        await store.receive(\.commandFinished) {
            $0.inFlight = nil
            $0.control.feedback = .notice(LeoControlCopy.completedNotice(.compact))
        }
        #expect(performed.value == [.compact])
        #expect(store.state.confirmation == nil)
    }

    @Test func aFailedInterruptShowsInlineNotAnAlert() async {
        let store = Self.store(Self.state()) {
            $0.daemonClient.perform = { _, _, _ in
                throw LeoDaemonError.daemon(code: "not_found", message: "no such agent", matches: [])
            }
        }
        await Self.interrupt(store)
        await store.receive(\.commandFinished) {
            $0.inFlight = nil
            $0.control.feedback = .error("no such agent")
        }
        #expect(store.state.alert == nil)
    }

    @Test func controlsHiddenWithoutAgentControlFeature() {
        let state = Self.state(supportsControl: false)
        #expect(!state.showsPrompt)
        #expect(!state.controlAvailability.canCompact)
        #expect(!state.controlAvailability.canClear)
        #expect(!state.canSend)
    }

    @Test func controlsOffForAnAgentThatIsNotRunning() {
        let state = Self.state(status: .stopped, draft: "hi")
        #expect(!state.canSend)
        #expect(!state.controlAvailability.canCompact)
    }

    @Test func interruptDoesNotNeedTheAgentControlFeature() {
        let state = Self.state(supportsControl: false)
        #expect(state.canInterrupt)
    }

    @Test func controlsWaitForAStartStopOrRestartInFlight() {
        var state = Self.state(draft: "hi")
        state.inFlight = .restart
        #expect(!state.canSend)
        #expect(!state.controlAvailability.canCompact)
        #expect(!state.canInterrupt)
    }

    @Test func lateControlReplyForOtherAgentIgnored() async {
        let store = Self.store(Self.state(draft: "hi"))
        let other = AgentRef(daemonID: "d-dionysus", name: "hera")
        await store.send(.messageFinished(other, .success(.queued)))
        await store.send(.commandFinished(other, .compact, .failure(Self.forbidden)))
    }

    @Test func theDraftSurvivesAgentUpdatesFromTheParent() {
        var state = Self.state(draft: "keep me")
        state.agent = Agent(.make("zeus", activity: .idle))
        #expect(state.control.draft == "keep me")
    }

    @Test func theDetailFollowsTheDaemonsAgentControlFeature() async {
        var initial = AppFeature.State()
        initial.fleet = Fleet.State(daemons: [.dionysus])
        initial.fleet.sessions[0].agents = [Agent(name: "zeus")]
        initial.detail = AgentDetail.State(daemon: .dionysus, agent: Agent(name: "zeus"), connection: .offline)
        let store = TestStore(initialState: initial) {
            AppFeature()
        } withDependencies: {
            $0.continuousClock = TestClock()
        }
        store.exhaustivity = .off

        await store.send(.fleet(.connected(
            PairedDaemon.dionysus.id, bootID: nil, features: LeoDaemonFeatures(["agent_control"]), LeoObservedState(agents: [.make("zeus")])
        )))

        #expect(store.state.detail?.control.supportsControl == true)
    }
}
