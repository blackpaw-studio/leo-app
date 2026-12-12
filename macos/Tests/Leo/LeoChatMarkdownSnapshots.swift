import AppKit
import Foundation
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

private let snapshotOutputDirectory = ProcessInfo.processInfo.environment["LEO_CHAT_MARKDOWN_SNAPSHOTS"]
    .map { URL(fileURLWithPath: $0, isDirectory: true) }

/// Renders the all-blocks fixture as an agent bubble and as your own bubble, a
/// plain message and a questions card with a Markdown question, light and dark,
/// to PNGs for a human to inspect. Only runs with
/// `LEO_CHAT_MARKDOWN_SNAPSHOTS=<output dir>`.
@MainActor @Suite(.enabled(if: snapshotOutputDirectory != nil), .timeLimit(.minutes(2)))
struct LeoChatMarkdownSnapshots {
    private static let columnWidth: CGFloat = 440
    private static let alpha = LeoAgentID(host: .local, name: "alpha")
    private static let base = Date(timeIntervalSince1970: 1_800_000_000)

    enum Scene: String, CaseIterable, Sendable {
        case agentFixture, ownFixture, plain, question
    }

    private func message(_ id: String, _ text: String, inbound: Bool = false) -> LeoChatMessage {
        LeoChatMessage(id: id, agent: "alpha", direction: inbound ? .inbound : .outbound, kind: .text, text: text, ts: Self.base)
    }

    private func questionCard() throws -> LeoChatMessage {
        let question = LeoChatQuestion(
            id: "q1", header: "Deploy", question: "Ship **v2** to `prod`? See [the plan](https://example.com/plan).",
            options: [LeoChatOption(value: "yes", label: "Yes"), LeoChatOption(value: "no", label: "No")]
        )
        return LeoChatMessage(
            id: "ask", agent: "alpha", direction: .outbound, kind: .ask, text: "The agent has a question", state: "open",
            ts: Self.base, input: try LeoChatInput(questions: [question])
        )
    }

    private func messages(for scene: Scene) throws -> [LeoChatMessage] {
        switch scene {
        case .agentFixture: [message("agent", LeoChatMarkdownFixture.allBlocks)]
        case .ownFixture: [message("own", LeoChatMarkdownFixture.allBlocks, inbound: true)]
        case .plain:
            [message("p1", "Deploy finished. Logs at https://example.com/logs — **all green**."), message("p2", "Thanks!", inbound: true)]
        case .question: [try questionCard()]
        }
    }

    @Test(arguments: Scene.allCases) func capture(_ scene: Scene) async throws {
        let directory = try #require(snapshotOutputDirectory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let client = FakeChatClient()
        let messages = try messages(for: scene)
        await client.enqueuePage(messages)
        let model = LeoChatPaneModel(
            clients: [.local: client], recorder: FakeVoiceRecorder(),
            attachmentDirectory: FileManager.default.temporaryDirectory.appending(path: "leo-md-snapshots-\(UUID().uuidString)")
        )
        await model.show(Self.alpha)
        for (name, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
            let column = VStack(alignment: .leading, spacing: 8) {
                ForEach(messages) { LeoChatMessageRow(message: $0, position: .single, chat: model) }
            }
            .padding(12)
            .frame(width: Self.columnWidth, alignment: .leading)
            .background(Color(nsColor: .windowBackgroundColor))
            let host = NSHostingView(rootView: column)
            host.appearance = NSAppearance(named: appearance)
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            host.layoutSubtreeIfNeeded()
            let rep = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: rep)
            let png = try #require(rep.representation(using: .png, properties: [:]))
            try png.write(to: directory.appending(path: "\(scene.rawValue)-\(name).png"))
        }
    }
}
