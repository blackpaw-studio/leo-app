import Foundation

/// The five first-use tips, in the order they are offered.
enum LeoTipID: String, CaseIterable, Sendable {
    case newAgent, inbox, brief, drawer, delegation

    var title: String {
        switch self {
        case .newAgent: "Start an agent"
        case .inbox: "Something needs you"
        case .brief: "Where was I?"
        case .drawer: "Panes and the drawer"
        case .delegation: "Your agents delegate"
        }
    }

    var message: String {
        switch self {
        case .newAgent: "Click + to start a coding agent in any project folder."
        case .inbox: "The Inbox collects questions and finished work from every agent, so you don't have to watch each terminal."
        case .brief: "Each agent keeps a short brief of its goal, decisions and open items. Read it to pick work back up."
        case .drawer: "Open the pane drawer for files, a browser and a terminal beside the agent."
        case .delegation: "Agents hand work to other agents by role. Tune which model does what here."
        }
    }
}

/// A fact that makes a tip relevant, beyond its control being on screen.
enum LeoTipEvent: Sendable { case firstAsk, firstDispatch }

/// Which tips the person has already dismissed; survives launches.
@MainActor protocol LeoTipStore: AnyObject {
    var dismissed: Set<LeoTipID> { get }
    func markDismissed(_ id: LeoTipID)
    func reset()
}

@MainActor final class LeoDefaultsTipStore: LeoTipStore {
    static let key = "leo.dismissedTips"
    private let defaults: UserDefaults
    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    var dismissed: Set<LeoTipID> {
        Set((defaults.stringArray(forKey: Self.key) ?? []).compactMap(LeoTipID.init(rawValue:)))
    }

    func markDismissed(_ id: LeoTipID) {
        defaults.set(dismissed.union([id]).map(\.rawValue).sorted(), forKey: Self.key)
    }

    func reset() { defaults.removeObject(forKey: Self.key) }
}

/// Decides which single tip to show next. Pure state: no views, no clock.
/// A tip is due once its control is on screen, its event (if it has one) has
/// happened and it hasn't been dismissed; setup being open holds them all.
@MainActor final class LeoTipScheduler {
    private let store: any LeoTipStore
    private let isSetupOpen: () -> Bool
    private var anchored: Set<LeoTipID> = []
    private var events: Set<LeoTipEvent> = []
    private var current: LeoTipID?

    init(store: any LeoTipStore, isSetupOpen: @escaping () -> Bool) {
        self.store = store
        self.isSetupOpen = isSetupOpen
    }

    func anchorAppeared(_ id: LeoTipID) { anchored.insert(id) }
    func anchorDisappeared(_ id: LeoTipID) { anchored.remove(id) }
    func eventOccurred(_ event: LeoTipEvent) { events.insert(event) }
    func showing(_ id: LeoTipID) { current = id }

    /// The tip went away without the person dismissing it (its anchor left): it stays due.
    func withdrawn(_ id: LeoTipID) {
        if current == id { current = nil }
    }

    func dismissed(_ id: LeoTipID) {
        store.markDismissed(id)
        if current == id { current = nil }
    }

    func resetAll() {
        store.reset()
        current = nil
    }

    func next() -> LeoTipID? {
        guard current == nil, !isSetupOpen() else { return nil }
        let done = store.dismissed
        return LeoTipID.allCases.first { anchored.contains($0) && !done.contains($0) && isRelevant($0) }
    }

    private func isRelevant(_ id: LeoTipID) -> Bool {
        switch id {
        case .inbox: events.contains(.firstAsk)
        case .delegation: events.contains(.firstDispatch)
        case .newAgent, .brief, .drawer: true
        }
    }
}
