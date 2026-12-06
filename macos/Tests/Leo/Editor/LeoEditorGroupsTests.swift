import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Editor groups (engine spec, "Tabs, groups and documents"): at most two
/// per row, side by side, over one document store. Open to the Side opens a
/// file in the second group, making it if needed; closing a group's last
/// tab removes the group; a file open in both is one document.
@MainActor
struct LeoEditorGroupsTests {
    private final class Prompts {
        var asked: [String] = []
    }

    private func makePane(answering answer: LeoUnsavedChangesChoice = .cancel) -> (LeoRowPane, Prompts) {
        let prompts = Prompts()
        let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
        pane.tabs.confirmUnsaved = { document in
            prompts.asked.append(document.displayName)
            return answer
        }
        return (pane, prompts)
    }

    private func file(_ path: String) -> LeoEditorFileID { LeoEditorFileID(host: .local, path: path) }

    private func names(_ tabs: LeoEditorTabs?) -> [String] { tabs?.tabs.compactMap { $0.document?.displayName } ?? [] }

    @Test
    func openToSideMakesASecondGroupHoldingTheFile() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, _) = makePane()
            try await pane.tabs.open(file(try sandbox.file("a.txt", "a")))
            #expect(pane.secondary == nil)

            let outcome = try await pane.openToSide(file(try sandbox.file("b.txt", "b")))

            #expect(outcome == .opened)
            #expect(pane.groups.count == 2)
            #expect(names(pane.tabs) == ["a.txt"])
            #expect(names(pane.secondary) == ["b.txt"])
            #expect(pane.focusedGroup == .secondary)
            #expect(pane.focused === pane.secondary)
            await pane.release()
        }
    }

    @Test
    func aFileOpenInBothGroupsIsOneDocument() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, _) = makePane()
            let a = file(try sandbox.file("a.txt", "a"))
            try await pane.tabs.open(a)

            try await pane.openToSide(a)

            let primary = try #require(pane.tabs.document)
            let side = try #require(pane.secondary?.document)
            #expect(primary === side)
            #expect(pane.tabs.store.referenceCount(of: primary) == 2)
            side.edit("a, edited")
            #expect(primary.text == "a, edited")
            await pane.release()
        }
    }

    @Test
    func closingTheSecondGroupsLastTabRemovesTheGroup() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, _) = makePane()
            try await pane.tabs.open(file(try sandbox.file("a.txt", "a")))
            try await pane.openToSide(file(try sandbox.file("b.txt", "b")))
            let side = try #require(pane.secondary)

            #expect(await side.closeSelected())

            #expect(pane.secondary == nil)
            #expect(pane.groups.count == 1)
            #expect(pane.focusedGroup == .primary)
            #expect(names(pane.tabs) == ["a.txt"])
            await pane.release()
        }
    }

    @Test
    func closingThePrimaryGroupsLastTabLeavesTheSecondaryAsTheOnlyGroup() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, _) = makePane()
            try await pane.tabs.open(file(try sandbox.file("a.txt", "a")))
            try await pane.openToSide(file(try sandbox.file("b.txt", "b")))
            let moved = try #require(pane.secondary?.selected)

            #expect(await pane.tabs.closeSelected())

            #expect(pane.secondary == nil)
            #expect(pane.groups.count == 1)
            #expect(pane.tabs.tabs.contains { $0 === moved })
            #expect(pane.tabs.selected === moved)
            #expect(pane.focusedGroup == .primary)
            await pane.release()
        }
    }

    @Test
    func neverMoreThanTwoGroupsAndASecondOpenGoesToTheOtherGroup() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, _) = makePane()
            try await pane.tabs.open(file(try sandbox.file("a.txt", "a")))
            try await pane.openToSide(file(try sandbox.file("b.txt", "b")))

            pane.focus(.primary)
            try await pane.openToSide(file(try sandbox.file("c.txt", "c")))
            #expect(pane.groups.count == 2)
            #expect(names(pane.secondary) == ["b.txt", "c.txt"])
            #expect(pane.focusedGroup == .secondary)

            try await pane.openToSide(file(try sandbox.file("d.txt", "d")))
            #expect(pane.groups.count == 2)
            #expect(names(pane.tabs) == ["a.txt", "d.txt"])
            #expect(pane.focusedGroup == .primary)
            await pane.release()
        }
    }

    @Test
    func aFileThatCannotOpenLeavesNoEmptyGroup() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, _) = makePane()
            try await pane.tabs.open(file(try sandbox.file("a.txt", "a")))

            await #expect(throws: (any Error).self) {
                try await pane.openToSide(self.file(sandbox.root + "/missing.txt"))
            }

            #expect(pane.secondary == nil)
            #expect(pane.focusedGroup == .primary)
            await pane.release()
        }
    }

    @Test
    func theGateAsksOnceAboutADirtyDocumentOpenInBothGroups() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, prompts) = makePane(answering: .discard)
            let a = file(try sandbox.file("a.txt", "a"))
            try await pane.tabs.open(a)
            try await pane.openToSide(a)
            pane.tabs.document?.edit("a, edited")
            #expect(pane.tabs.store.dirtyDocuments.count == 1)
            #expect(pane.hasUnsavedEdits)

            let gate = LeoUnsavedEditorsGate { _, _ in false }
            let entries = pane.editors.map { LeoUnsavedEditorsGate.Entry(editor: $0, bringForward: {}) }
            #expect(entries.count == 2)
            let goesAhead = await gate.resolve(entries)

            #expect(goesAhead)
            #expect(prompts.asked == ["a.txt"])
            #expect(!pane.hasUnsavedEdits)
            await pane.release()
        }
    }

    @Test
    func closingAPaneClosesBothGroupsAskingOncePerDocument() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, prompts) = makePane(answering: .discard)
            let a = file(try sandbox.file("a.txt", "a"))
            try await pane.tabs.open(a)
            try await pane.openToSide(a)
            try await pane.openToSide(file(try sandbox.file("b.txt", "b")))
            pane.tabs.tab(for: a)?.document?.edit("a, edited")

            #expect(await pane.closeAll())

            #expect(prompts.asked == ["a.txt"])
            #expect(pane.secondary == nil)
            #expect(!pane.isOpen)
        }
    }

    // MARK: - Opens in flight when their group retires

    private func makeGatedPane(_ reads: LeoGatedReads, answering answer: LeoUnsavedChangesChoice = .cancel) -> (LeoRowPane, Prompts) {
        let prompts = Prompts()
        let pane = LeoRowPane(makeAccess: reads.makeAccess)
        pane.tabs.confirmUnsaved = { document in
            prompts.asked.append(document.displayName)
            return answer
        }
        return (pane, prompts)
    }

    @Test
    func anOpenToSideStillReadingLandsInThePrimaryWhenItsGroupMovesIntoIt() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let f = try sandbox.file("f.txt", "f")
            let reads = LeoGatedReads([f])
            let (pane, prompts) = makeGatedPane(reads, answering: .discard)
            try await pane.tabs.open(file(try sandbox.file("a.txt", "a")))
            try await pane.openToSide(file(try sandbox.file("b.txt", "b")))
            pane.focus(.primary)
            let pending = Task { try await pane.openToSide(self.file(f)) }
            await reads.waitUntilReading(f)

            // The primary's last tab closes: the secondary's tabs move into it.
            #expect(await pane.tabs.closeSelected())
            #expect(pane.secondary == nil)
            reads.release(f)
            _ = try await pending.value

            #expect(names(pane.tabs).contains("f.txt"))
            #expect(pane.groups.count == 1)
            let document = try #require(pane.tabs.tab(for: file(f))?.document)
            #expect(pane.tabs.store.referenceCount(of: document) == 1)
            // The file is closable and its edits are seen: one prompt, from the visible tab.
            document.edit("f, edited")
            #expect(pane.editors.contains { LeoUnsavedEditorsGate.hasUnsavedEdits($0) })
            #expect(await pane.closeAll())
            #expect(prompts.asked == ["f.txt"])
        }
    }

    @Test
    func aPlainOpenIntoTheFocusedSecondaryStillReadingLandsInThePrimaryWhenItsLastTabCloses() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let f = try sandbox.file("f.txt", "f")
            let reads = LeoGatedReads([f])
            let (pane, _) = makeGatedPane(reads)
            try await pane.tabs.open(file(try sandbox.file("a.txt", "a")))
            try await pane.openToSide(file(try sandbox.file("b.txt", "b")))
            let side = try #require(pane.secondary)
            #expect(pane.focused === side)
            let pending = Task { try await pane.focused.open(self.file(f)) }
            await reads.waitUntilReading(f)

            #expect(await side.closeSelected())
            #expect(pane.secondary == nil)
            reads.release(f)
            _ = try await pending.value

            #expect(names(pane.tabs) == ["a.txt", "f.txt"])
            #expect(pane.tabs.selected?.document?.displayName == "f.txt")
            await pane.release()
        }
    }

    @Test
    func aSecondOpenToSideSurvivesTheFirstOnesFailureDroppingTheEmptyGroup() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let slow = try sandbox.file("slow.txt", "s")
            let missing = sandbox.root + "/missing.txt"
            let reads = LeoGatedReads([slow])
            let (pane, _) = makeGatedPane(reads)
            try await pane.tabs.open(file(try sandbox.file("a.txt", "a")))
            let pending = Task { try await pane.openToSide(self.file(slow)) }
            await reads.waitUntilReading(slow)

            await #expect(throws: (any Error).self) { try await pane.openToSide(self.file(missing)) }
            reads.release(slow)
            _ = try await pending.value

            #expect(Set(pane.editors.compactMap { $0.document?.displayName }) == ["a.txt", "slow.txt"])
            let document = try #require(pane.editors.first { $0.document?.displayName == "slow.txt" }?.document)
            #expect(pane.tabs.store.referenceCount(of: document) == 1)
            await pane.release()
        }
    }

    @Test
    func aDirtyDocumentMovedIntoThePrimaryStillPromptsOnce() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, prompts) = makePane(answering: .discard)
            try await pane.tabs.open(file(try sandbox.file("a.txt", "a")))
            try await pane.openToSide(file(try sandbox.file("b.txt", "b")))
            pane.secondary?.document?.edit("b, edited")
            #expect(await pane.tabs.closeSelected())
            #expect(pane.secondary == nil)

            #expect(pane.hasUnsavedEdits)
            #expect(await pane.closeAll())

            #expect(prompts.asked == ["b.txt"])
        }
    }

    @Test
    func aTabDroppingOutOnItsOwnMovesTheSecondGroupInWithoutTakingFocus() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, _) = makePane()
            try await pane.tabs.open(file(try sandbox.file("a.txt", "a")))
            try await pane.openToSide(file(try sandbox.file("b.txt", "b")))
            let before = pane.tabs.focusRequest

            // The primary's only document goes by itself, not by a user's close.
            await pane.tabs.selected?.release()

            #expect(pane.secondary == nil)
            #expect(names(pane.tabs) == ["b.txt"])
            #expect(pane.tabs.focusRequest == before)
            await pane.release()
        }
    }

    @Test
    func theUsersOwnCloseOfTheLastTabMovesFocusToTheTabsThatMovedIn() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, _) = makePane()
            try await pane.tabs.open(file(try sandbox.file("a.txt", "a")))
            try await pane.openToSide(file(try sandbox.file("b.txt", "b")))
            let before = pane.tabs.focusRequest

            #expect(await pane.tabs.closeTab(try #require(pane.tabs.selected), byUser: true))

            #expect(names(pane.tabs) == ["b.txt"])
            #expect(pane.tabs.focusRequest == before + 1)
            await pane.release()
        }
    }
}
