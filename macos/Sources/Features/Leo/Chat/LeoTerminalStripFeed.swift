import Foundation
import LeoKit

/// Polls one agent's terminal text and publishes the rows the chat's live
/// strip shows. Ghostty has no "content changed" callback, so this reads on a
/// timer; it publishes only when the rows differ.
@MainActor final class LeoTerminalStripFeed: ObservableObject {
    /// The terminal text cache lives this long; polling faster reads the same text.
    static let pollInterval = Duration.milliseconds(500)

    @Published private(set) var lines: [String] = []
    private(set) var agent: LeoAgentID?
    private let sleep: (Duration) async throws -> Void

    init(sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.sleep = sleep
    }

    /// Reads once now, then every `pollInterval` until cancelled. Switching to
    /// another agent clears the previous agent's rows before the first read,
    /// so they never show under the new one.
    func run(agent: LeoAgentID, read: @MainActor () -> String?) async {
        if self.agent != agent {
            self.agent = agent
            publish([])
        }
        while !Task.isCancelled {
            publish(Self.rows(from: read()))
            do { try await sleep(Self.pollInterval) } catch { return }
        }
    }

    /// The strip's rows for a full screen of text. A text that ends in a newline
    /// would put an empty row where the status row is, hiding it from the filter.
    static func rows(from text: String?) -> [String] {
        guard let text else { return [] }
        var screen = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        if text.hasSuffix("\n") { screen.removeLast() }
        return TerminalStripLines.rows(screen)
    }

    /// The rows for `agent`: none until the feed has switched to it, so a strip
    /// that mounts for a new agent before its poll starts never shows the last one's.
    func lines(for agent: LeoAgentID) -> [String] {
        self.agent == agent ? lines : []
    }

    private func publish(_ next: [String]) {
        guard next != lines else { return }
        lines = next
    }
}
