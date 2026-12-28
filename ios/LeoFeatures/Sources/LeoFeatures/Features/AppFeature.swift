import ComposableArchitecture
import Foundation
import LeoKit

/// The app root: the selected tab, the fleet of daemons, the Chats inbox and
/// open thread, the selected agent, the pairing sheet, and push registration.
@Reducer
public struct AppFeature {
    @ObservableState
    public struct State: Equatable {
        /// The tab on screen; Chats at launch.
        public var selectedTab = AppTab.chats
        /// The Chats tab's selected thread. Independent of `detail`: each tab
        /// keeps its own selection.
        public var chat: ChatThread.State?
        public var chats = ChatList.State()
        public var daemons = Daemons.State()
        /// The Agents tab's selected agent. Selection, not presentation: on
        /// iPhone the split view collapses it onto the list's navigation stack.
        public var detail: AgentDetail.State?
        /// The Appearance sheet, opened by a long press on an agent row.
        @Presents public var appearance: AgentAppearance.State?
        public var fleet = Fleet.State()
        /// The open move, copy or duplicate flow (B-324); its prompts and
        /// alerts are shown over everything.
        @Presents public var move: AgentMove.State?
        /// Each daemon's move hosts, read when it connects with `agent_move`.
        public var moveDestinations: [DaemonSession.ID: LeoMoveDestinations] = [:]
        @Presents public var pairing: Pairing.State?
        public var push = PushNotifications.State()
        /// Whether the paired daemons have been read from disk yet.
        public var hasLoadedDaemons = false
        /// Settings > Chat: when a thread's live terminal strip shows.
        @Shared(.liveTerminalMode) public var liveTerminalMode
        /// Settings > Agent browser on this iPhone (B-305).
        @Shared(.agentBrowserEnabled) public var isAgentBrowserEnabled
        /// A tapped notification's agent, opened once the fleet has it.
        public var pendingAgent: AgentRef?
        /// A tapped chat notification's thread, opened once its daemon is known.
        public var pendingChat: AgentRef?
        /// Unsent answers of questions cards in threads that aren't open, by
        /// agent then message id. A thread's state is replaced when another
        /// opens, so its drafts wait here; they leave when their thread
        /// reopens and the card turns out settled (`ChatThread.State.merge`).
        public var parkedQuestionsDrafts: [AgentRef: [String: LeoChatQuestionsDraft]] = [:]
        /// Agents-tab blocks whose hidden stopped agents the user revealed.
        /// In memory only: a relaunch hides them again.
        public var revealedStopped: Set<AgentsListSection.ID> = []

        public init() {}
    }

    public enum Action: BindableAction {
        /// Settings > Agent browser on this iPhone.
        case agentBrowserToggled(Bool)
        case agentTapped(AgentRef)
        /// The "N stopped" row of a block (named by its own ID): reveals or hides its stopped agents.
        case stoppedRowTapped(AgentsListSection.ID)
        case appearance(PresentationAction<AgentAppearance.Action>)
        /// Long press > Appearance. Ignored for a daemon that doesn't
        /// advertise `agent_appearance`.
        case appearanceRequested(AgentRef)
        case binding(BindingAction<State>)
        case chat(ChatThread.Action)
        case chatNotificationAction(LeoChatNotificationResponse)
        case chatNotificationActionFinished
        /// A tapped chat notification (the app may have just launched for it).
        case chatNotificationOpened(AgentRef)
        case chatOpened(AgentRef)
        /// The user popped the open thread back to the inbox (iPhone).
        case chatPopped
        case chats(ChatList.Action)
        /// The Chats tab appeared: start keeping unread counts.
        case chatsEntryAppeared
        case daemons(Daemons.Action)
        case detail(AgentDetail.Action)
        /// The user popped the agent detail back to the list (iPhone).
        case detailPopped
        case fleet(Fleet.Action)
        case move(PresentationAction<AgentMove.Action>)
        /// Move To, Copy To or Duplicate on an agent: opens the flow. Ignored
        /// for a daemon without `agent_move` and for an agent that moved away.
        case moveRequested(AgentRef, AgentMove.Intent)
        case moveHostsLoaded(DaemonSession.ID, LeoMoveDestinations)
        /// A tapped notification (the app may have just launched for it).
        case notificationOpened(AgentRef)
        case pairButtonTapped
        case pairing(PresentationAction<Pairing.Action>)
        case push(PushNotifications.Action)
        case scenePhaseChanged(isActive: Bool)
        case liveTerminalModeChanged(LiveTerminalMode)
        /// Settings > Stats style.
        case statsStyleSelected(LeoStatsStyle)
        case tabSelected(AppTab)
        case task
    }

    @Dependency(\.chatClient) var chatClient
    @Dependency(\.date) var date
    @Dependency(\.inboxSeenStore) var inboxSeenStore
    @Dependency(\.clientTools) var clientTools
    @Dependency(\.chatNotifier) var chatNotifier
    @Dependency(\.agentDirectory) var agentDirectory
    @Dependency(\.daemonClient) var daemonClient
    @Dependency(\.pairedDaemons) var pairedDaemons
    @Dependency(\.progressNotifier) var progressNotifier
    @Dependency(\.secrets) var secrets
    private let stripReducer = TerminalStrip()

    public init() {}

    public var body: some ReducerOf<Self> {
        CombineReducers {
            BindingReducer()
            Scope(state: \.chats, action: \.chats) { ChatList() }
            Scope(state: \.fleet, action: \.fleet) { Fleet() }
            Scope(state: \.daemons, action: \.daemons) { Daemons() }
            Scope(state: \.push, action: \.push) { PushNotifications() }
            Reduce { state, action in
                switch action {
                case .agentTapped(let ref):
                    state.pendingAgent = nil
                    guard let session = state.fleet.sessions[id: ref.daemonID],
                          let agent = session.agents[id: ref.name] else { return .none }
                    state.selectAgent(ref, session: session, agent: agent)
                    return markSeen(ref, state: &state)

                case .stoppedRowTapped(let id):
                    if !state.revealedStopped.insert(id).inserted { state.revealedStopped.remove(id) }
                    return .none

                case .appearanceRequested(let ref):
                    guard let session = state.fleet.sessions[id: ref.daemonID], session.supportsAppearance,
                          let agent = session.agents[id: ref.name] else { return .none }
                    state.appearance = AgentAppearance.State(daemon: session.daemon, agentName: ref.name, appearance: agent.appearance, displayName: agent.displayName)
                    return .none

                case .chatNotificationAction(let response):
                    return perform(response)

                case .chatNotificationOpened(let ref):
                    state.selectedTab = .chats
                    state.pendingChat = ref
                    return .none

                case .chatOpened(let ref), .chats(.newChatPicked(let ref)), .chats(.rowTapped(let ref)):
                    return .merge(openChat(ref, state: &state), markSeen(ref, state: &state))

                case .chatPopped:
                    state.parkChatDrafts()
                    let closing = closeChat(state: &state)
                    state.chat = nil
                    return closing

                case .chatsEntryAppeared:
                    guard !state.chats.isActive else { return .none }
                    state.chats.isActive = true
                    return .send(.chats(.refresh(state.fleet.sessions.map(\.daemon))))

                case .daemons(.delegate(.add)), .pairButtonTapped:
                    state.pairing = Pairing.State()
                    return .none

                case .daemons(.delegate(.forget(let id))):
                    if state.detail?.daemon.id == id { state.detail = nil }
                    if state.appearance?.daemon.id == id { state.appearance = nil }
                    if state.move?.daemon.id == id { state.move = nil }
                    state.moveDestinations[id] = nil
                    if state.daemons.machine?.id == id { state.daemons.machine = nil }
                    guard let daemon = state.fleet.sessions[id: id]?.daemon else { return fleet(.daemonRemoved(id), state: &state) }
                    // Push reads the daemon's token before the removal deletes it.
                    return .concatenate(push(.daemonForgotten(daemon), state: &state), fleet(.daemonRemoved(id), state: &state))

                case .daemons(.delegate(.openMachine(let id))):
                    guard let session = state.fleet.sessions[id: id] else { return .none }
                    state.daemons.machine = MachineSettings.State(link: MachineLink(session: session))
                    return .none

                case .daemons(.delegate(.retry(let id))):
                    return fleet(.retryButtonTapped(id), state: &state)

                case .daemons(.delegate(.visibilityChanged(let isVisible))):
                    return fleet(.statsVisibilityChanged(isVisible), state: &state)

                case .statsStyleSelected(let style):
                    return fleet(.statsStyleChanged(style), state: &state)

                case .fleet(.connected(let id, _, _, _)):
                    // Chats load only once the user has seen their entry.
                    let daemon = state.chats.isActive ? state.fleet.sessions[id: id]?.daemon : nil
                    let refresh: Effect<Action> = daemon.map { .send(.chats(.refresh([$0]))) } ?? .none
                    return .merge(
                        push(.daemonReconnected(id), state: &state), refresh, resyncChat(on: id, state: state), loadMoveHosts(id, state: state)
                    )

                case .move(.presented(.delegate(.completed))):
                    // The flow stays up while it has an alert to show.
                    let id = state.move?.daemon.id
                    if state.move?.alert == nil { state.move = nil }
                    return id.map { fleet(.refreshRequested($0), state: &state) } ?? .none

                case .move(.presented(.delegate(.hidden))):
                    let id = state.move?.daemon.id
                    state.move = nil
                    return id.map { fleet(.refreshRequested($0), state: &state) } ?? .none

                case .move(.presented(.delegate(.dismissed))):
                    state.move = nil
                    return .none

                case .moveHostsLoaded(let id, let destinations):
                    state.moveDestinations[id] = destinations
                    return .none

                case .moveRequested(let ref, let intent):
                    state.openMove(ref, intent)
                    return .none

                case .detail(.moveRequested(let intent)):
                    if let ref = state.detail?.ref { state.openMove(ref, intent) }
                    return .none

                case .fleet(.sequenceGap(let id)):
                    return resyncChat(on: id, state: state)

                case .fleet(.eventReceived(let id, .chat(_, let event))):
                    let ref = AgentRef(daemonID: id, name: event.message.agent)
                    let toThread: Effect<Action> = state.chat?.ref == ref ? .send(.chat(.chatEvent(event))) : .none
                    return .concatenate(.send(.chats(.chatEvent(id, event, isOpen: state.isChatOnScreen(ref)))), toThread)

                case .fleet(.eventReceived(let id, .agentSeen(_, let agent, let seenAt))):
                    return .send(.chats(.agentSeen(id, agent: agent, seenAt: seenAt)))

                case .fleet(.taskFinished(let id, let finish)):
                    return notify(finish, daemonID: id, state: state)

                case .detail(.dismissTaskRequested(let taskID)):
                    guard let ref = state.detail?.ref else { return .none }
                    return fleet(.dismissTask(ref.daemonID, agent: ref.name, id: taskID), state: &state)

                case .fleet(.daemonsLoaded(let daemons)):
                    state.hasLoadedDaemons = true
                    return push(.daemonsLoaded(daemons), state: &state)

                case .notificationOpened(let ref):
                    state.selectedTab = .agents
                    state.pendingAgent = ref
                    return .none

                case .pairing(.presented(.delegate(.paired(let daemon)))):
                    state.pairing = nil
                    return .merge(fleet(.daemonAdded(daemon), state: &state), push(.daemonPaired(daemon), state: &state))

                case .pairing(.presented(.delegate(.cancel))):
                    state.pairing = nil
                    return .none

                case .detail(.chatButtonTapped):
                    guard let ref = state.detail?.ref else { return .none }
                    state.openChat(ref)
                    return markSeen(ref, state: &state)

                case .chat(.infoButtonTapped):
                    state.selectedTab = .agents
                    if let ref = state.chat?.ref, state.detail?.ref != ref,
                       let session = state.fleet.sessions[id: ref.daemonID], let agent = session.agents[id: ref.name] {
                        state.selectAgent(ref, session: session, agent: agent)
                    }
                    return .none

                case .chat(.annotator(.presented(.discardPrompt(.presented(.keepEditing))))):
                    // The user chose the marks over the notification's thread.
                    state.pendingChat = nil
                    return .none

                case .tabSelected(let tab):
                    state.selectedTab = tab
                    return .none

                case .scenePhaseChanged(let isActive):
                    let terminal: Effect<Action> = state.detail?.destination?.terminal == nil
                        ? .none
                        : .send(.detail(.destination(.presented(.terminal(.scenePhaseChanged(isActive: isActive))))))
                    let chatTerminal: Effect<Action> = state.chat?.terminal == nil
                        ? .none
                        : .send(.chat(.terminal(.presented(.scenePhaseChanged(isActive: isActive)))))
                    let pushCheck: Effect<Action> = isActive ? push(.becameActive, state: &state) : .none
                    let settings: Effect<Action> = state.daemons.machine == nil
                        ? .none
                        : .send(.daemons(.machine(.presented(.scenePhaseChanged(isActive: isActive)))))
                    let strip: Effect<Action> = state.chat == nil
                        ? .none
                        : stripReducer.reduce(into: &state.chat!.strip, action: .scenePhaseChanged(isActive: isActive)).map { .chat(.strip($0)) }
                    let clientTools = clientTools
                    // Background: answer in-flight browser calls before the streams close.
                    let browser: Effect<Action> = .run { _ in isActive ? await clientTools.resume() : await clientTools.suspend() }
                    return .merge(fleet(.scenePhaseChanged(isActive: isActive), state: &state), terminal, chatTerminal, strip, pushCheck, settings, browser)

                case .agentBrowserToggled(let isOn):
                    state.$isAgentBrowserEnabled.withLock { $0 = isOn }
                    let clientTools = clientTools
                    return .run { _ in await clientTools.setEnabled(isOn) }
                case .liveTerminalModeChanged(let mode):
                    state.$liveTerminalMode.withLock { $0 = mode }
                    return .none

                case .detailPopped:
                    state.detail = nil
                    return .none

                case .task:
                    let (clientTools, isOn) = (clientTools, state.isAgentBrowserEnabled)
                    return .merge(.run { _ in await clientTools.setEnabled(isOn) }, fleet(.task, state: &state))

                case .fleet:
                    return saveAgentDirectory(state)

                case .appearance, .binding, .chat, .chatNotificationActionFinished, .chats, .daemons, .detail, .move, .pairing, .push:
                    return .none
                }
            }
            .ifLet(\.$pairing, action: \.pairing) { Pairing() }
            .ifLet(\.$appearance, action: \.appearance) { AgentAppearance() }
            .ifLet(\.$move, action: \.move) { AgentMove() }
            .ifLet(\.detail, action: \.detail) { AgentDetail() }
            .ifLet(\.chat, action: \.chat) { ChatThread() }
            Reduce { state, _ in
                state.openPendingAgent()
                state.leaveAnnotatorForPendingChat()
                let opening = state.readyPendingChat().map { openChat($0, state: &state) } ?? .none
                state.syncDetail()
                state.syncAppearance()
                state.syncChat()
                state.decideChatFilter()
                state.clearViewedChatUnread()
                state.chats.dropOpenAsks(ofHosts: state.fleet.sessions.filter { !$0.connection.isConnected }.map(\.id))
                let viewed = markSeenWhileViewing(state: &state)
                return .merge(opening, viewed, state.machineLinkUpdate(), state.terminalRunningUpdates(), state.reconcileStrip(stripReducer))
            }
        }
    }

    /// An agent that finishes or errors while its chat is on screen was seen finishing:
    /// mark it, so it does not land in the inbox as unread.
    private func markSeenWhileViewing(state: inout State) -> Effect<Action> {
        guard let ref = state.chat?.ref, state.isChatOnScreen(ref),
              let session = state.fleet.sessions[id: ref.daemonID], let signal = session.agents[id: ref.name]?.attention,
              signal.state == .finished || signal.state == .errored,
              state.chats.seen.isUnread(ref.leoAgentID, at: signal.at, revision: signal.revision, bootID: session.bootID)
        else { return .none }
        return markSeen(ref, state: &state)
    }

    /// Opening an agent (detail or chat) marks it seen in the inbox, unless it
    /// is blocked or not loaded yet: looking at an agent that needs you must
    /// not dismiss it.
    private func markSeen(_ ref: AgentRef, state: inout State) -> Effect<Action> {
        let session = state.fleet.sessions[id: ref.daemonID]
        let known = session.flatMap { session in session.agents[id: ref.name].map { ChatList.inboxAgent($0, session: session) } }
        guard LeoInbox.marksSeenOnOpen(known, openAsks: state.chats.openAsks) else { return .none }
        return ChatList.markSeen(
            state.seenTargets(ref), state: &state.chats, now: { date.now }, store: inboxSeenStore, chatClient: chatClient, secrets: secrets
        ).map(Action.chats)
    }

    /// Opens `ref`'s thread; a different thread already open is closed first.
    private func openChat(_ ref: AgentRef, state: inout State) -> Effect<Action> {
        guard state.chat?.ref != ref, state.fleet.sessions[id: ref.daemonID] != nil else {
            state.openChat(ref)
            return .none
        }
        let closing = closeChat(state: &state)
        state.openChat(ref)
        return closing
    }

    /// Cancels what the open thread's strip is attached to, before the thread
    /// is replaced or cleared: the strip's connection lives at the root, so
    /// dropping its state would leave the attach running. Its full terminal is
    /// cancelled by the presentation going away with the thread.
    private func closeChat(state: inout State) -> Effect<Action> {
        guard state.chat != nil else { return .none }
        let isRunning = state.chat?.agent?.canOpenTerminal ?? false
        return stripReducer.reconcile(&state.chat!.strip, wantsVisible: false, isAgentRunning: isRunning).map { .chat(.strip($0)) }
    }

    /// Events from `daemonID` may have been lost (a reconnect or a sequence
    /// gap): the open thread on it reloads.
    private func resyncChat(on daemonID: DaemonSession.ID, state: State) -> Effect<Action> {
        state.chat?.daemon.id == daemonID ? .send(.chat(.resync)) : .none
    }

    /// Reads a connected daemon's move hosts, when it can move agents at all.
    private func loadMoveHosts(_ id: DaemonSession.ID, state: State) -> Effect<Action> {
        guard let session = state.fleet.sessions[id: id], session.supportsMove else { return .none }
        let (daemon, daemonClient, secrets) = (session.daemon, daemonClient, secrets)
        return .run { send in
            guard let saved = try? secrets.load(daemon.id) else {
                await send(.moveHostsLoaded(id, .unavailable))
                return
            }
            await send(.moveHostsLoaded(id, await daemonClient.moveHosts(DaemonConnection(daemon: daemon, secrets: saved))))
        }
    }

    /// The finish notification, unless the user is already looking at that
    /// agent, or turned notifications off.
    private func notify(_ finish: LeoTaskFinish, daemonID: DaemonSession.ID, state: State) -> Effect<Action> {
        let ref = AgentRef(daemonID: daemonID, name: finish.agent)
        guard state.push.isEnabled, !state.isWatching(ref) else { return .none }
        let outcome: ProgressNotification.Outcome = finish.task.state == .failed ? .failed : .succeeded
        let name = state.fleet.agent(ref)?.displayName ?? finish.agent
        let notification = ProgressNotification(ref: ref, agentName: name, taskTitle: finish.task.title, outcome: outcome)
        return .run { [progressNotifier] _ in await progressNotifier.post(notification) }
    }

    /// The agents of every paired daemon, for the Control's picker (the
    /// extension can't read the Keychain, so it reads this snapshot). The
    /// client skips a write that changes nothing.
    private func saveAgentDirectory(_ state: State) -> Effect<Action> {
        let targets = state.fleet.sessions.flatMap { session in
            session.agents.map { LeoAgentTarget(machineID: session.daemon.id, machineName: session.daemon.name, agent: $0.name) }
        }
        return .run { [agentDirectory] _ in await agentDirectory.write(targets) }
    }

    private func fleet(_ action: Fleet.Action, state: inout State) -> Effect<Action> {
        Fleet().reduce(into: &state.fleet, action: action).map(Action.fleet)
    }

    /// Replies or answers from a notification action. The app may have
    /// launched in the background for it, so the daemon comes from disk.
    private func perform(_ response: LeoChatNotificationResponse) -> Effect<Action> {
        let target: LeoPushTarget = switch response {
        case .reply(let target, _, _), .answer(let target, _, _), .retry(let target, _): target
        }
        return .run { [chatClient, chatNotifier, pairedDaemons, secrets] send in
            do {
                guard let daemon = try pairedDaemons.load().first(where: { $0.id == target.daemonID }) else {
                    throw ChatConnectionError.missingCredentials
                }
                let connection = try secrets.connection(for: daemon)
                switch response {
                case .reply(_, let text, let replyTo):
                    _ = try await chatClient.send(connection, target.agent, LeoChatDraft(text: text, replyTo: replyTo))
                case .answer(_, let messageID, let value):
                    _ = try await chatClient.answer(connection, target.agent, messageID, .choice(value))
                case .retry(_, let text):
                    do {
                        _ = try await chatClient.send(connection, target.agent, LeoChatDraft(text: text))
                    } catch {
                        // Never drop the text: offer Retry again.
                        await chatNotifier.sendFailed(LeoAgentRetryPayload(target: target, machine: daemon.name, text: text))
                    }
                }
            } catch LeoChatAnswerError.settled {
                // Answered elsewhere or expired: the notification was stale.
            } catch {
                await chatNotifier.actionFailed(target.agent, error.localizedDescription)
            }
            await send(.chatNotificationActionFinished)
        }
    }

    private func push(_ action: PushNotifications.Action, state: inout State) -> Effect<Action> {
        PushNotifications().reduce(into: &state.push, action: action).map(Action.push)
    }
}
