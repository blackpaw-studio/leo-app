import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A hunk header names the declaration around its first change, from the
/// grammar: git's funcname heuristic picks the last line that starts with a
/// letter, which for Swift is often the wrong declaration.
@MainActor
struct LeoDiffViewSymbolTests {
    static let old = """
        enum LeoEditorSaveOutcome: Equatable, Sendable {
            case saved
            case conflict
        }

        @MainActor final class LeoEditorDocument: ObservableObject {
            let fileID: Int
            let language: String
            var text: String
            var isDirty = false
            var diskState = 0
            var readOnlyReason: String?
        }

        """
    static let new = old.replacingOccurrences(of: "    var text: String\n", with: "    let buffer: String\n    var text: String { buffer }\n")

    @Test func headerSymbolComesFromTheGrammar() async throws {
        let rig = LeoDiffViewRig()
        defer { Task { await rig.close() } }
        // git's heuristic names the enum above the class.
        let gitSymbol = "enum LeoEditorSaveOutcome: Equatable, Sendable {"
        let hunks = LeoDiffFixtures.hunks(old: Self.old, new: Self.new).map {
            LeoHunk(oldStart: $0.oldStart, oldCount: $0.oldCount, newStart: $0.newStart, newCount: $0.newCount, symbol: gitSymbol, lines: $0.lines)
        }
        try #require(hunks.count == 1)
        rig.controller.show(LeoDiffFixtures.content(path: "Sources/Document.swift", hunks: hunks, old: Self.old, shown: Self.new))
        rig.layOut()
        await rig.controller.settle()

        let header = try #require(rig.controller.hunkHeaderView(at: 0))
        #expect(header.symbolText == "@MainActor final class LeoEditorDocument: ObservableObject", "the declaration, not the bare name")
    }

    static let tabs = """
        @MainActor final class LeoEditorTabs {
            var tabs: [Int] = []

            /// Closes a tab.
            func close(_ id: Int) {
                tabs.removeAll { $0 == id }
            }
        }

        """

    /// A change to a function's doc comment or attributes is a change to that
    /// function: the header names its declaration, not the type around it (05a).
    @Test(arguments: [
        ("doc comment", tabs.replacingOccurrences(of: "/// Closes a tab.\n", with: "/// Closes a tab and remembers it.\n")),
        ("attribute", tabs.replacingOccurrences(of: "    func close", with: "    @discardableResult\n    func close")),
    ])
    func aDocCommentOrAttributeChangeNamesItsDeclaration(change: String, new: String) async throws {
        let rig = LeoDiffViewRig()
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content(
            path: "Sources/Tabs.swift", hunks: LeoDiffFixtures.hunks(old: Self.tabs, new: new), old: Self.tabs, shown: new))
        rig.layOut()
        await rig.controller.settle()

        #expect(rig.controller.hunkHeaderView(at: 0)?.symbolText == "func close(_ id: Int)", "\(change)")
    }

    @Test func headerKeepsGitsSymbolWithoutAGrammar() async throws {
        let rig = LeoDiffViewRig()
        defer { Task { await rig.close() } }
        let old = "alpha\nbeta\ngamma\n"
        let new = "alpha\nBETA\ngamma\n"
        let hunks = LeoDiffFixtures.hunks(old: old, new: new).map {
            LeoHunk(oldStart: $0.oldStart, oldCount: $0.oldCount, newStart: $0.newStart, newCount: $0.newCount, symbol: "section one", lines: $0.lines)
        }
        rig.controller.show(LeoDiffFixtures.content(path: "notes.unknownext", hunks: hunks, old: old, shown: new))
        rig.layOut()
        await rig.controller.settle()

        #expect(rig.controller.hunkHeaderView(at: 0)?.symbolText == "section one")
    }

    /// Until the grammar answers, a header shows nothing rather than git's guess
    /// (the "import Foundation" above a hunk that sits in a class).
    @Test func headerShowsNoSymbolUntilTheGrammarAnswers() async throws {
        let rig = LeoDiffViewRig()
        defer { Task { await rig.close() } }
        let gitSymbol = "enum LeoEditorSaveOutcome: Equatable, Sendable {"
        let hunks = LeoDiffFixtures.hunks(old: Self.old, new: Self.new).map {
            LeoHunk(oldStart: $0.oldStart, oldCount: $0.oldCount, newStart: $0.newStart, newCount: $0.newCount, symbol: gitSymbol, lines: $0.lines)
        }
        rig.controller.show(LeoDiffFixtures.content(path: "Sources/Document.swift", hunks: hunks, old: Self.old, shown: Self.new))
        rig.layOut()

        #expect(rig.controller.hunkHeaderView(at: 0)?.symbolText == "", "git's guess is not shown while the grammar loads")
        await rig.controller.settle()
        #expect(rig.controller.hunkHeaderView(at: 0)?.symbolText.hasPrefix("@MainActor final class LeoEditorDocument") == true)
    }
}
