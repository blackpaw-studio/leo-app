import ComposableArchitecture
import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

/// How the Chats tab splits its rows into the daemon's sidebar sections.
struct ChatSectionsTests {
    private static func agent(_ name: String, working: Bool = false, stopped: Bool = false) -> Agent {
        Agent(name: name, status: stopped ? .stopped : .running, activity: working ? .working : nil)
    }

    private static func row(
        _ name: String, daemon: PairedDaemon = .dionysus, second: Int? = nil, working: Bool = false, stopped: Bool = false, inFleet: Bool = true
    ) -> ChatRow {
        let agent = agent(name, working: working, stopped: stopped)
        return ChatRow(
            ref: AgentRef(daemonID: daemon.id, name: name), daemonName: nil, lastMessage: second.map { .make("m-\(name)", agent: name, second: $0) },
            unread: 0, isRunning: !stopped, section: .recent, agent: inFleet ? agent : nil
        )
    }

    @Test func assistantIsPinnedOnlyWhenFlat() {
        let assistant = Self.row("assistant", second: 1)
        let zeus = Self.row("zeus", second: 9)
        #expect(ChatList.isOrderedBefore(assistant, zeus, pinsAssistant: true))
        #expect(!ChatList.isOrderedBefore(assistant, zeus, pinsAssistant: false))
        #expect(ChatList.isOrderedBefore(zeus, assistant, pinsAssistant: false))
    }
}
