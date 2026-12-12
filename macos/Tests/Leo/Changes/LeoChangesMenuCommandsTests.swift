import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// View ▸ Previous/Next File and Previous/Next Change: when each is enabled, and the keys they hold.
@MainActor
struct LeoChangesMenuCommandsTests {
    private func state(
        current: String?, shown: Bool = true, hunks: Int = 2, paths: [String] = ["a", "b", "c"]
    ) -> LeoChangesMenuState {
        LeoChangesMenuState(isDiffShown: shown, navigation: LeoChangedFileNavigation(paths: paths, current: current), hunkCount: hunks)
    }

    private func enabled(_ state: LeoChangesMenuState?) -> [LeoChangesMenuCommands.Command: Bool] {
        Dictionary(uniqueKeysWithValues: LeoChangesMenuCommands.Command.allCases.map { ($0, LeoChangesMenuCommands.isEnabled($0, in: state)) })
    }

    @Test func everyItemIsDisabledWithNoDiffShowing() {
        #expect(enabled(nil).values.allSatisfy { !$0 })
        #expect(enabled(state(current: "b", shown: false)).values.allSatisfy { !$0 })
    }

    @Test func aMiddleFileEnablesEveryItem() {
        #expect(enabled(state(current: "b")).values.allSatisfy { $0 })
    }

    @Test func theFileItemsNeedANeighbour() {
        let first = enabled(state(current: "a"))
        #expect(first[.previousFile] == false)
        #expect(first[.nextFile] == true)
        let last = enabled(state(current: "c"))
        #expect(last[.previousFile] == true)
        #expect(last[.nextFile] == false)
        let only = enabled(state(current: "a", paths: ["a"]))
        #expect(only[.previousFile] == false)
        #expect(only[.nextFile] == false)
    }

    @Test func theChangeItemsNeedAHunk() {
        let none = enabled(state(current: "b", hunks: 0))
        #expect(none[.previousChange] == false)
        #expect(none[.nextChange] == false)
        #expect(none[.nextFile] == true, "the file items don't depend on the hunks")
    }

    @Test func theMenuHoldsTheFourItemsOnTheirKeysAndNoOtherItemSharesThem() throws {
        let shortcuts = try LeoMenuXib.shortcuts()
        let expected: [(action: String, shortcut: String)] = [
            ("showPreviousLeoChangedFile:", "⌃⌥⌘["), ("showNextLeoChangedFile:", "⌃⌥⌘]"),
            ("showPreviousLeoChange:", "⌥⇧⌘["), ("showNextLeoChange:", "⌥⇧⌘]"),
        ]
        for (action, shortcut) in expected {
            let holders = shortcuts.filter { $0.shortcut == shortcut }
            #expect(holders.map(\.action) == [action], "\(shortcut) belongs to \(action) alone")
        }
    }
}
