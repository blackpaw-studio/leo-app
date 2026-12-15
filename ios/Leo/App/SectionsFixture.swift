#if DEBUG
import ComposableArchitecture
import LeoFeatures
import LeoKit
import UIKit

/// Two machines (`-sectionsFixture`): Dionysus with `sidebar_layout` and a
/// tiles section, a rows section and agents in none; Hestia without it. For the
/// sections screenshots and the long-press menu. Writes go to an in-memory
/// layout that enforces `base_rev`, so a move shows up. No daemon is needed.
enum SectionsFixture {
    static var isRequested: Bool { ProcessInfo.processInfo.arguments.contains("-sectionsFixture") }

    /// `-sectionsMoveLeoApp`: moves the last emoji rows agent (leo-app) into the
    /// tiles section a few seconds after launch, the move that flips every
    /// row's image width while one item changes cell kind.
    static var movesOnLaunch: Bool { ProcessInfo.processInfo.arguments.contains("-sectionsMoveLeoApp") }

    @MainActor
    static func moveAfterLaunch(_ store: StoreOf<AppFeature>) {
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(4))
            store.send(.fleet(.moveToSection(AgentRef(daemonID: dionysus.id, name: "leo-app"), sectionID: assistants)))
        }
    }

    /// `-sectionsRestyle` (with `-sectionsAllStyles`): the Chips section becomes Focus while the
    /// Agents tab is on screen, then Chips again, the way a Mac restyle arrives over SSE.
    static var restylesOnLaunch: Bool { ProcessInfo.processInfo.arguments.contains("-sectionsRestyle") }

    @MainActor
    static func restyleAfterLaunch(_ store: StoreOf<AppFeature>) {
        Task { @MainActor in
            for (rev, raw) in [(4, "focus"), (5, "chips"), (6, "focus"), (7, "chips")] {
                try? await Task.sleep(for: .seconds(4))
                let sections = styleSections.map { section in
                    section.id.hasSuffix("004")
                        ? LeoAgentSection(id: section.id, name: section.name, density: .tiles, styleRaw: raw, agents: section.agents)
                        : section
                }
                store.send(.fleet(.layoutLoaded(dionysus.id, LeoSectionLayout(rev: rev, sections: sections))))
            }
        }
    }

    private static func daemon(_ name: String) -> PairedDaemon {
        PairedDaemon(
            id: "fixture-\(name)", name: name, baseURL: URL(string: "https://\(name.lowercased()).lan")!, urls: [],
            deviceID: "fixture-device", pairedAt: Date(timeIntervalSince1970: 0)
        )
    }

    private static let dionysus = daemon("Dionysus")
    private static let hestia = daemon("Hestia")

    private static let assistants = "5C1E0000-0000-4000-8000-000000000001"
    private static let pinned = "9A0B0000-0000-4000-8000-000000000002"

    private static let looks: [String: LeoAgentAppearance] = [
        "home": LeoAgentAppearance(emoji: "🏠", color: .orange, emojiSource: .manual, colorSource: .manual),
        "health": LeoAgentAppearance(emoji: "🫀", color: .red, emojiSource: .manual, colorSource: .manual),
        "trader": LeoAgentAppearance(emoji: "📈", color: .green, emojiSource: .manual, colorSource: .manual),
        "radio": LeoAgentAppearance(emoji: "📻", color: nil, emojiSource: .manual),
        "leo-app": LeoAgentAppearance(emoji: "🦁", color: .indigo, emojiSource: .manual, colorSource: .manual),
    ]

    private static func agent(
        _ name: String, activity: LeoActivity = .idle, status: LeoAgentStatus = .running, attention: LeoAttentionSignal? = nil
    ) -> LeoObservedAgent {
        LeoObservedAgent(
            name: name, status: status, activity: activity, currentAction: nil, lastActivityAt: nil, attention: attention,
            startedAt: nil, template: "coding", harness: "claude", appearance: looks[name]
        )
    }

    private static let styleAgents = [
        agent("athena"), agent("ajax", activity: .working), agent("notes2"), agent("scratch2"),
        agent("alpha"), agent("beta", activity: .working), agent("gamma"), agent("delta", status: .stopped),
    ]

    private static let states: [String: LeoObservedState] = [
        dionysus.id: LeoObservedState(agents: [
            agent("home", attention: LeoAttentionSignal(state: .needsInput, revision: 1)),
            agent("health"), agent("trader", activity: .working), agent("radio", status: .stopped),
            agent("leo-app", activity: .working), agent("scratch"), agent("notes"),
        ] + (allStyles ? styleAgents : [])),
        hestia.id: LeoObservedState(agents: [agent("athena"), agent("ajax", activity: .working)]),
    ]

    /// `-sectionsTilesLast`: Dionysus alone, every agent sectioned, the tiles section last: the
    /// shape where nothing but the screen's own background sits under the grid.
    private static var tilesLast: Bool { ProcessInfo.processInfo.arguments.contains("-sectionsTilesLast") }

    /// `-sectionsAllStyles`: Dionysus alone, one section per style (Focus sorted by Activity), for the style screenshots.
    private static var allStyles: Bool { ProcessInfo.processInfo.arguments.contains("-sectionsAllStyles") }

    /// `-sectionsFocusFirst`: the style sections in reverse, so Focus sits at the top of the screen.
    private static var focusFirst: Bool { ProcessInfo.processInfo.arguments.contains("-sectionsFocusFirst") }

    /// `-sectionsHideStopped` (with `-sectionsAllStyles`): every style section hides its stopped agents.
    private static var hidesStopped: Bool { ProcessInfo.processInfo.arguments.contains("-sectionsHideStopped") }

    private static let styled = LeoSectionLayout(rev: 3, sections: styleSections)

    private static var styleSections: [LeoAgentSection] {
        let hiding: Bool? = hidesStopped ? true : nil
        let sections = [
            LeoAgentSection(id: "A0000000-0000-4000-8000-000000000001", name: "Rows", density: .rows, styleRaw: "", hideStopped: hiding, agents: ["scratch", "notes"]),
            LeoAgentSection(id: "A0000000-0000-4000-8000-000000000002", name: "Compact", density: .rows, styleRaw: "compact", hideStopped: hiding, agents: ["athena", "ajax"]),
            LeoAgentSection(id: "A0000000-0000-4000-8000-000000000003", name: "Tiles", density: .tiles, styleRaw: "", hideStopped: hiding, agents: ["health", "radio"]),
            LeoAgentSection(id: "A0000000-0000-4000-8000-000000000004", name: "Chips", density: .tiles, styleRaw: "chips", hideStopped: hiding, agents: ["trader", "notes2", "scratch2"]),
            LeoAgentSection(
                id: "A0000000-0000-4000-8000-000000000005", name: "Focus", density: .tiles, styleRaw: "focus", sort: .activity, hideStopped: hiding,
                agents: ["home", "leo-app", "alpha", "beta", "gamma", "delta"]
            ),
        ]
        return focusFirst ? sections.reversed() : sections
    }

    private static let initial = allStyles ? styled : tilesLast ? LeoSectionLayout(rev: 3, sections: [
        LeoAgentSection(id: pinned, name: "Pinned", density: .rows, agents: ["leo-app", "scratch", "notes"]),
        LeoAgentSection(id: assistants, name: "Assistants", density: .tiles, agents: ["home", "health", "trader", "radio"]),
    ]) : LeoSectionLayout(rev: 3, sections: [
        LeoAgentSection(id: assistants, name: "Assistants", density: .tiles, agents: ["home", "health", "trader", "radio"]),
        LeoAgentSection(id: pinned, name: "Pinned", density: .rows, agents: ["leo-app"]),
    ])

    static func prepare(_ values: inout DependencyValues) {
        let layout = LockIsolated(initial)
        values.pairedDaemons.load = { [dionysus, hestia] in tilesLast || allStyles ? [dionysus] : [dionysus, hestia] }
        values.pairedDaemons.save = { _ in }
        values.secrets.load = { _ in DaemonSecrets(token: "fixture") }
        values.daemonClient.events = { connection in
            AsyncThrowingStream {
                let features = connection.daemonID == dionysus.id ? ["sidebar_layout"] : []
                $0.yield(.hello(seq: 1, at: nil, version: "0.92.0", serverTime: nil, bootID: "fixture", features: features))
            }
        }
        values.daemonClient.fetchState = { states[$0.daemonID] ?? LeoObservedState(agents: []) }
        values.daemonClient.sectionLayout = { _ in layout.value }
        values.daemonClient.putSectionLayout = { _, baseRev, sections in
            try layout.withValue { current in
                guard baseRev == current.rev else { throw LeoSectionLayoutError.conflict(current: current) }
                current = LeoSectionLayout(rev: current.rev + 1, sections: sections)
                return current
            }
        }
        values.daemonClient.moveHosts = { _ in .unavailable }
        // No permission prompt over the screenshots.
        values.pushClient.authorization = { .denied }
        values.chatClient.threads = { _ in [] }
        values.chatClient.messages = { _, _, _ in LeoChatPage(messages: [], hasMore: false) }
        values.chatClient.markRead = { _, _, _ in }
    }
}
#endif
