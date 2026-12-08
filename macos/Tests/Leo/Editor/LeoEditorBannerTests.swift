import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Which inline banner the pane shows: a disk conflict first, then a
/// failed save, then the read-only notice.
@MainActor
struct LeoEditorBannerTests {
    private func open(_ sandbox: LeoFileSandbox, _ name: String, _ contents: String) async throws -> LeoEditorDocument {
        let path = try sandbox.file(name, contents)
        return try await LeoEditorDocument.open(LeoEditorFileID(host: .local, path: path), access: LeoFileAccessor.local(), policy: .default)
    }

    @Test func aCleanDocumentInSyncHasNoBanner() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let document = try await open(sandbox, "a.txt", "a")
            #expect(LeoEditorBanner.current(for: document) == nil)
            #expect(LeoEditorBanner.current(for: nil) == nil)
        }
    }

    /// A pending quit waiting on this editor's disk or connection says so
    /// first, with the way out (B-022, D-038) -- above even a conflict.
    @Test func aQuitWaitingOnTheEditorOffersToQuitAnyway() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let document = try await open(sandbox, "a.txt", "a")
            document.edit("mine")
            try sandbox.file("a.txt", "theirs, longer")
            await document.checkDisk()

            let banner = try #require(LeoEditorBanner.current(for: document, isQuitWaiting: true))
            #expect(banner.actions == [.quitAnyway])
            #expect(banner.message == "Quitting is waiting for localhost to finish with “\u{2068}a.txt\u{2069}”.")
            #expect(LeoEditorBanner.Action.quitAnyway.title == "Quit Anyway…")
            #expect(LeoEditorBanner.current(for: document)?.actions == [.keepMine, .takeAgents])
            #expect(LeoEditorBanner.current(for: nil, isQuitWaiting: true) == nil)
        }
    }

    /// The pane shows it only once the close is actually waiting on the
    /// disk or connection -- never before or over its own prompt, so it
    /// doesn't flash ahead of each prompt -- and its button makes the offer.
    @Test(.timeLimit(.minutes(1)))
    func thePaneOffersToQuitAnywayOnlyOnceTheCloseIsWaiting() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            // The open's own access, which its cancel closes, apart from the document's.
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let reader = LeoHangingAccess(LeoFileAccessor.local())
            var accesses = [access, reader]
            let model = LeoEditorPaneModel(makeAccess: { _ in accesses.removeFirst() })
            let pane = LeoEditorPaneViewController(model: model)
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "a")))
            model.document?.edit("b")
            let (answers, answer) = AsyncStream<LeoUnsavedChangesChoice>.makeStream()
            let (prompts, prompted) = AsyncStream<Void>.makeStream()
            model.confirmUnsaved = { _ in
                prompted.yield()
                for await choice in answers { return choice }
                return .cancel
            }
            var offers = 0

            // As the gate does, just before asking the editor to close.
            model.leaveAnyway = { offers += 1 }
            #expect(pane.shownBanner == nil, "not before its prompt")
            let closing = Task { await model.close() }
            for await _ in prompts { break }
            #expect(pane.shownBanner == nil, "not over its own prompt")

            access.hangsWrites = true
            answer.yield(.save)
            await access.waitUntilWriting()
            #expect(pane.shownBanner?.actions == [.quitAnyway], "the save isn't coming back")
            pane.perform(.quitAnyway)
            #expect(offers == 1)

            access.release()
            #expect(await closing.value)
            #expect(pane.shownBanner == nil)
        }
    }

    /// The banner view itself follows the gate: shown when a pending quit
    /// starts waiting on the editor, back to "Closing…" while no quit is
    /// pending, and hidden once the close is done.
    @Test(.timeLimit(.minutes(1)))
    func theBannerViewFollowsThePendingQuit() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let model = LeoEditorPaneModel(makeAccess: { _ in access })
            let pane = LeoEditorPaneViewController(model: model)
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "a")))
            model.document?.edit("b")
            model.confirmUnsaved = { _ in .save }
            access.hangsWrites = true
            // As the gate does: set before the close, while nothing waits.
            model.leaveAnyway = {}
            await nextTurn()
            #expect(pane.banner.isHidden)

            let closing = Task { await model.close() }
            await access.waitUntilWriting()
            #expect(await eventually { !pane.banner.isHidden && pane.banner.banner?.actions == [.quitAnyway] })

            model.isOfferShowing = true
            #expect(await eventually { pane.banner.banner?.isEnabled == false }, "disabled while an offer is up")
            model.isOfferShowing = false
            #expect(await eventually { pane.banner.banner?.isEnabled == true })

            model.leaveAnyway = nil
            #expect(await eventually { pane.banner.banner?.actions == [] }, "still closing, with no quit to leave")
            model.leaveAnyway = {}
            #expect(await eventually { pane.banner.banner?.actions == [.quitAnyway] })

            access.release()
            #expect(await closing.value)
            #expect(await eventually { pane.banner.isHidden })
        }
    }

    private func nextTurn() async {
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }

    /// After Don't Save, while the close waits on the document's in-flight
    /// work, the text is read-only: nothing typed then would be kept (or,
    /// worse, written by a save queued behind it).
    @Test(.timeLimit(.minutes(1)))
    func theTextIsReadOnlyWhileTheCloseWaits() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let model = LeoEditorPaneModel(makeAccess: { _ in access })
            let pane = LeoEditorPaneViewController(model: model)
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "a")))
            model.document?.edit("b")
            await nextTurn()
            #expect(pane.textView.isEditable)
            model.confirmUnsaved = { _ in .discard }
            access.hangsWrites = true
            let commandS = Task { await model.document?.save() }
            await access.waitUntilWriting()

            let closing = Task { await model.close() }
            #expect(await eventually { model.isWaitingToClose })
            #expect(await eventually { !pane.textView.isEditable })

            access.release()
            _ = await commandS.value
            #expect(await closing.value)
        }
    }

    /// A close queued behind an operation that isn't coming back (a read
    /// that hangs) is waiting from the start.
    @Test(.timeLimit(.minutes(1)))
    func aCloseQueuedBehindAHungOperationIsWaiting() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let model = LeoEditorPaneModel(makeAccess: { _ in access })
            let pane = LeoEditorPaneViewController(model: model)
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "a")))
            model.document?.edit("b")
            model.leaveAnyway = {}
            access.hangsReads = true
            let opening = Task { try? await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("b.txt", "b"))) }
            await access.waitUntilReading()

            let closing = Task { await model.close() }
            #expect(await eventually { pane.shownBanner?.actions == [.quitAnyway] })

            model.confirmUnsaved = { _ in .discard }
            access.release()
            _ = await opening.value
            #expect(await closing.value)
        }
    }

    /// A close waiting on the disk or connection with no quit behind it
    /// (a plain ⌘W) says so calmly, with nothing to press (B-024); a
    /// pending quit's offer to leave comes first.
    @Test func aCloseWaitingOnTheEditorSaysClosing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let document = try await open(sandbox, "a.txt", "a")
            document.edit("mine")
            try sandbox.file("a.txt", "theirs, longer")
            await document.checkDisk()

            #expect(LeoEditorBanner.current(for: document, isWaitingToClose: true) == Self.closing)
            #expect(LeoEditorBanner.current(for: document, isQuitWaiting: true, isWaitingToClose: true)?.actions == [.quitAnyway])
            #expect(LeoEditorBanner.current(for: nil, isWaitingToClose: true) == nil)
        }
    }

    private static let closing = LeoEditorBanner(symbol: "hourglass", message: "Closing “\u{2068}a.txt\u{2069}”…", actions: [])

    /// A plain ⌘W behind a hung save: the text locks, and the pane says why.
    @Test(.timeLimit(.minutes(1)))
    func aPlainCloseBehindAHungSaveSaysClosing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let model = LeoEditorPaneModel(makeAccess: { _ in access })
            let pane = LeoEditorPaneViewController(model: model)
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "a")))
            model.document?.edit("b")
            model.confirmUnsaved = { _ in .save }
            access.hangsWrites = true

            let closing = Task { await model.close() }
            await access.waitUntilWriting()

            #expect(model.isWaitingToClose)
            #expect(await eventually { pane.banner.banner == Self.closing })
            #expect(!pane.banner.isHidden)
            #expect(!pane.textView.isEditable)
            access.release()
            #expect(await closing.value)
            #expect(await eventually { pane.banner.isHidden })
        }
    }

    /// A close queued behind a slow open is waiting, but nothing is decided
    /// yet: the text stays editable (it may still be kept) until the close's
    /// prompt is answered, and locks only then (B-024).
    @Test(.timeLimit(.minutes(1)))
    func aCloseQueuedBehindASlowOpenLocksTheTextOnlyOnceItsPromptIsAnswered() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            // The open's own access, which its cancel closes, apart from the document's.
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let reader = LeoHangingAccess(LeoFileAccessor.local())
            var accesses = [access, reader]
            let model = LeoEditorPaneModel(makeAccess: { _ in accesses.removeFirst() })
            let pane = LeoEditorPaneViewController(model: model)
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "a")))
            model.document?.edit("b")
            let (answers, answer) = AsyncStream<LeoUnsavedChangesChoice>.makeStream()
            let (prompts, prompted) = AsyncStream<Void>.makeStream()
            model.confirmUnsaved = { _ in
                prompted.yield()
                for await choice in answers { return choice }
                return .cancel
            }
            reader.hangsReads = true
            let opening = Task { try? await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("b.txt", "b"))) }
            await reader.waitUntilReading()

            let closing = Task { await model.close() }
            #expect(await eventually { pane.banner.banner == Self.closing }, "waiting behind the open")
            #expect(pane.textView.isEditable, "not locked before its prompt")

            reader.release()
            for await _ in prompts { break }
            answer.yield(.cancel)
            #expect(await opening.value == .cancelled)
            for await _ in prompts { break }
            await nextTurn()
            #expect(pane.textView.isEditable, "not locked over its own prompt")

            access.hangsWrites = true
            answer.yield(.save)
            await access.waitUntilWriting()
            #expect(await eventually { !pane.textView.isEditable }, "locked once the prompt is answered")
            access.release()
            #expect(await closing.value)
        }
    }

    /// Overlapping closes: one cancelled at its prompt ends while the
    /// next, decided (Don't Save), still waits on a save in flight. The
    /// pane stays locked, and closing, until that one is done.
    @Test(.timeLimit(.minutes(1)))
    func aCloseThatEndsEarlyLeavesAnotherCloseLocked() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let model = LeoEditorPaneModel(makeAccess: { _ in access })
            let pane = LeoEditorPaneViewController(model: model)
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "a")))
            model.document?.edit("b")
            var answers: [LeoUnsavedChangesChoice] = [.cancel, .discard]
            model.confirmUnsaved = { _ in answers.removeFirst() }
            access.hangsWrites = true
            let commandS = Task { await model.document?.save() }
            await access.waitUntilWriting()

            let first = Task { await model.close() }
            let second = Task { await model.close() }
            #expect(await first.value == false)
            #expect(await eventually { model.isCommittedToClose && !pane.textView.isEditable })
            await nextTurn()

            #expect(model.isCommittedToClose, "the first close ending doesn't unlock the second")
            #expect(model.isWaitingToClose)
            #expect(!pane.textView.isEditable)
            #expect(pane.banner.banner == Self.closing)
            access.release()
            _ = await commandS.value
            #expect(await second.value)
            #expect(!model.isCommittedToClose && !model.isWaitingToClose)
        }
    }

    /// Once a close is decided, the model refuses edits itself -- a
    /// keystroke that lands before the view's lock does isn't taken (the
    /// close would drop it) -- and the view puts the model's text back.
    @Test(.timeLimit(.minutes(1)))
    func aKeystrokeRacingTheLockIsRefusedAndUndone() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let model = LeoEditorPaneModel(makeAccess: { _ in access })
            let pane = LeoEditorPaneViewController(model: model)
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "a")))
            model.document?.edit("b")
            await nextTurn()
            model.confirmUnsaved = { _ in .discard }
            access.hangsWrites = true
            let commandS = Task { await model.document?.save() }
            await access.waitUntilWriting()
            let closing = Task { await model.close() }
            #expect(await eventually { model.isCommittedToClose })

            #expect(!model.edit("typed", revision: model.document?.contentRevision ?? 0))
            #expect(model.document?.text == "b")
            pane.textView.string = "b, typed"
            pane.textDidChange(Notification(name: NSText.didChangeNotification, object: pane.textView))
            #expect(model.document?.text == "b", "not taken")
            #expect(pane.textView.string == "b", "put back")

            access.release()
            _ = await commandS.value
            #expect(await closing.value)
        }
    }

    /// Review P2: a keystroke racing the lock is refused before it lands,
    /// so it leaves nothing on the (shared) undo stack: after the save fails
    /// and the close is called off, ⌘Z doesn't delete a real character at
    /// the refused keystroke's range.
    @Test(.timeLimit(.minutes(1)))
    func aRefusedKeystrokeLeavesNothingToUndo() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let access = LeoHangingAccess(LeoFileAccessor.local())
            let model = LeoEditorPaneModel(makeAccess: { _ in access })
            let pane = LeoEditorPaneViewController(model: model)
            let path = try sandbox.file("a.txt", "a")
            try await model.open(LeoEditorFileID(host: .local, path: path))
            model.document?.edit("bcd")
            await nextTurn()
            model.confirmUnsaved = { _ in .save }
            access.hangsWrites = true
            let closing = Task { await model.close() }
            await access.waitUntilWriting()
            #expect(model.isCommittedToClose)

            // The view's lock hasn't landed yet.
            pane.textView.isEditable = true
            pane.textView.setSelectedRange(NSRange(location: 0, length: 0))
            pane.textView.insertText("x", replacementRange: pane.textView.selectedRange())
            #expect(pane.textView.string == "bcd")
            // Someone else writes the file: the save conflicts, the close is off.
            _ = try sandbox.file("a.txt", "changed elsewhere")
            access.release()
            #expect(await closing.value == false)

            pane.textView.isEditable = true
            pane.textView.undo(nil)

            #expect(pane.textView.string == "bcd")
            #expect(model.document?.text == "bcd")
            await model.release()
        }
    }

    /// Before any close is decided, edits go through the model as ever.
    @Test func editsGoThroughWhileNoCloseIsDecided() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let model = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() })
            try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "a")))
            #expect(model.edit("b", revision: model.document?.contentRevision ?? 0))
            #expect(model.document?.text == "b")
            #expect(model.document?.isDirty == true)
        }
    }

    private func eventually(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition(), ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        return condition()
    }

    private static let rocket = LeoAgentEditLabel(agent: "Rocket", machine: "This Mac")
    private static let devbox = LeoAgentEditLabel(agent: nil, machine: "devbox")

    /// 06b: who changed it, where, and why saving is paused; Compare… only
    /// once something is wired to it (step 9).
    @Test func conflictCopyAndActions() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let document = try await open(sandbox, "a.txt", "a")
            document.edit("mine")
            try sandbox.file("a.txt", "theirs, longer")
            await document.checkDisk()

            let banner = try #require(LeoEditorBanner.current(for: document, label: Self.rocket))
            #expect(banner.message == "Rocket changed this file on This Mac while you have unsaved edits. Saving is paused.")
            #expect(banner.actions == [.keepMine, .takeAgents])
            #expect(banner.lead == "Rocket changed this file on This Mac", "the lead phrase is the bold part")
            #expect(banner.message.hasPrefix(try #require(banner.lead)))
            #expect(banner.isWarning)
            let compare = try #require(LeoEditorBanner.current(for: document, label: Self.rocket, canCompare: true))
            #expect(compare.actions == [.compare, .keepMine, .takeAgents])
            #expect(LeoEditorBanner.Action.compare.title == "Compare\u{2026}")
            #expect(LeoEditorBanner.Action.keepMine.title == "Keep Mine")
            #expect(LeoEditorBanner.Action.takeAgents.title == "Take Agent\u{2019}s")
        }
    }

    @Test func nonAgentRowWording() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let document = try await open(sandbox, "a.txt", "a")
            document.edit("mine")
            try sandbox.file("a.txt", "theirs, longer")
            await document.checkDisk()

            let banner = try #require(LeoEditorBanner.current(for: document, label: Self.devbox))
            #expect(banner.message == "This file changed on devbox while you have unsaved edits. Saving is paused.")
        }
    }

    @Test func deletedCleanOffersRestore() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let document = try await open(sandbox, "a.txt", "a")
            try FileManager.default.removeItem(atPath: sandbox.path("a.txt"))
            await document.checkDisk()

            let banner = try #require(LeoEditorBanner.current(for: document, label: Self.rocket))
            #expect(banner.message == "Rocket deleted this file")
            #expect(banner.actions == [.close, .restore])
            #expect(LeoEditorBanner.current(for: document, label: Self.devbox)?.message == "This file was deleted on devbox")
            #expect(LeoEditorBanner.Action.restore.title == "Restore")
            #expect(LeoEditorBanner.Action.close.title == "Close")
        }
    }

    @Test func deletedDirtyOffersSaveToRecreate() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let document = try await open(sandbox, "a.txt", "a")
            document.edit("mine")
            try FileManager.default.removeItem(atPath: sandbox.path("a.txt"))
            await document.checkDisk()

            let banner = try #require(LeoEditorBanner.current(for: document, label: Self.rocket))
            #expect(banner.message == "Rocket deleted this file")
            #expect(banner.actions == [.saveToRecreate, .close])
            #expect(LeoEditorBanner.Action.saveToRecreate.title == "Save to Recreate")
        }
    }

    /// Every outcome of a banner action says what happened: a failure, a
    /// further conflict, a save waiting on the machine.
    @Test func actionOutcomesHaveNotes() {
        #expect(LeoEditorBanner.note(for: .saved, label: Self.rocket) == nil)
        #expect(LeoEditorBanner.note(for: .unchanged, label: Self.rocket) == nil)
        #expect(LeoEditorBanner.note(for: .needsResolution, label: Self.rocket) == nil)
        #expect(LeoEditorBanner.note(for: .conflict, label: Self.rocket) == "Rocket changed this file again. Nothing was written.")
        #expect(LeoEditorBanner.note(for: .conflict, label: Self.devbox) == "This file changed again on devbox. Nothing was written.")
        #expect(LeoEditorBanner.note(for: .failed("Permission denied"), label: Self.rocket) == "Couldn\u{2019}t save: Permission denied")
        #expect(LeoEditorBanner.note(for: .pending, label: Self.devbox) == "devbox is offline. Nothing was written; saving waits for it to reconnect.")
        #expect(LeoEditorBanner.note(for: .readOnly, label: Self.rocket) == "This file is read-only.")
    }

    @Test func aNoteRidesTheBanner() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let document = try await open(sandbox, "a.txt", "a")
            document.edit("mine")
            try sandbox.file("a.txt", "theirs, longer")
            await document.checkDisk()

            #expect(LeoEditorBanner.current(for: document, note: "Hello")?.note == "Hello")
            #expect(LeoEditorBanner.current(for: document)?.note == nil)
        }
    }

    // MARK: Outcomes in the pane

    private func conflictedPane(
        _ sandbox: LeoFileSandbox, access: any LeoFileAccess = LeoFileAccessor.local(), policy: LeoEditorContentPolicy = .default,
        theirs: String = "theirs, longer"
    ) async throws -> (pane: LeoEditorPaneViewController, document: LeoEditorDocument) {
        let model = LeoEditorPaneModel(makeAccess: { _ in access }, policy: policy)
        let pane = LeoEditorPaneViewController(model: model)
        pane.agentName = { "Rocket" }
        pane.loadViewIfNeeded()
        try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "one")))
        let document = try #require(model.document)
        document.edit("mine")
        try sandbox.file("a.txt", theirs)
        #expect(await document.checkDisk() == .conflict)
        return (pane, document)
    }

    /// Keep Mine over a newer agent write conflicts again: the banner says
    /// so, instead of looking as if nothing happened.
    @Test func keepMineConflictingAgainSaysSo() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, document) = try await conflictedPane(sandbox)
            try sandbox.file("a.txt", "theirs again, even longer")

            await pane.keepMine()

            #expect(document.diskState == .changed)
            #expect(pane.shownBanner?.note == "Rocket changed this file again. Nothing was written.")
            #expect(pane.banner.banner?.note == pane.shownBanner?.note)
            #expect(pane.shownBanner?.actions == [.keepMine, .takeAgents])
        }
    }

    /// A failed write isn't hidden behind the conflict banner.
    @Test func keepMineFailingShowsTheError() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let (pane, document) = try await conflictedPane(sandbox, access: access)
            access.isOffline = true

            await pane.keepMine()

            #expect(document.diskState == .changed)
            let note = try #require(pane.shownBanner?.note)
            #expect(note.hasPrefix("Couldn\u{2019}t save: "))
            #expect(try sandbox.contents("a.txt") == "theirs, longer")
        }
    }

    /// Take Agent's refusing a version that isn't editable text says why,
    /// and keeps the conflict.
    @Test func takeAgentsRefusingNonTextSaysWhy() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let policy = LeoEditorContentPolicy(editableLimit: 20, readLimit: 1000)
            let (pane, document) = try await conflictedPane(
                sandbox, policy: policy, theirs: String(repeating: "theirs, past the limit\n", count: 3)
            )

            await pane.takeAgents()

            #expect(document.text == "mine")
            #expect(document.diskState == .changed)
            let note = try #require(pane.shownBanner?.note)
            #expect(note.contains("Reload from Disk"))
        }
    }

    // MARK: Save from the unsaved-changes sheet

    /// A pane whose sheet answers Save, on a dirty a.txt that `disturb` then changes on disk.
    private func closingPane(
        _ sandbox: LeoFileSandbox, disturb: () throws -> Void
    ) async throws -> (pane: LeoEditorPaneViewController, model: LeoEditorPaneModel) {
        let model = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() })
        let pane = LeoEditorPaneViewController(model: model)
        pane.loadViewIfNeeded()
        try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "one")))
        let document = try #require(model.document)
        document.edit("mine")
        try disturb()
        _ = await document.checkDisk()
        await leoWaitUntil { !pane.banner.isHidden }
        model.confirmUnsaved = { _ in .save }
        return (pane, model)
    }

    /// Close, then the sheet's Save, on a deleted file: the save can't go
    /// through, and the banner (which says why) flashes instead of the
    /// close just not happening.
    @Test func sheetSaveOnADeletedFileFlashesTheBanner() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, model) = try await closingPane(sandbox) { try FileManager.default.removeItem(atPath: sandbox.path("a.txt")) }

            #expect(await model.close() == false)

            #expect(pane.banner.flashCount == 1)
            #expect(!FileManager.default.fileExists(atPath: sandbox.path("a.txt")))
            #expect(model.document?.isDirty == true)
        }
    }

    @Test func sheetSaveOnAConflictedFileFlashesTheBanner() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, model) = try await closingPane(sandbox) { try sandbox.file("a.txt", "theirs, longer") }

            #expect(await model.close() == false)

            #expect(pane.banner.flashCount == 1)
            #expect(try sandbox.contents("a.txt") == "theirs, longer")
        }
    }

    @Test func aFailedSaveShowsItsMessageUntilDismissed() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.directory("locked")
            let path = try sandbox.file("locked/a.txt", "a")
            let document = try await LeoEditorDocument.open(
                LeoEditorFileID(host: .local, path: path), access: LeoFileAccessor.local(), policy: .default
            )
            try sandbox.chmod("locked", 0o555)
            document.edit("b")
            await document.save()

            let banner = try #require(LeoEditorBanner.current(for: document))
            #expect(banner.message == LeoFileAccessError.permissionDenied(path: path).localizedDescription)
            #expect(banner.actions == [.dismissError])
            document.dismissError()
            #expect(LeoEditorBanner.current(for: document) == nil)
        }
    }

    @Test func aReadOnlyFileShowsItsNotice() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let path = sandbox.path("latin1.txt")
            try Data([0x63, 0x61, 0x66, 0xE9]).write(to: URL(fileURLWithPath: path))
            let document = try await LeoEditorDocument.open(
                LeoEditorFileID(host: .local, path: path), access: LeoFileAccessor.local(), policy: .default
            )

            #expect(LeoEditorBanner.current(for: document) == LeoEditorBanner(
                symbol: "lock", message: LeoEditorReadOnlyReason.notUTF8.notice, actions: []
            ))
        }
    }

    /// B-278: a preview is read-only by nature, so says nothing about it;
    /// deleted on disk, it has no version of its own to keep.
    @Test func deletedPreviewHasNoKeepMine() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let temp = try LeoFileSandbox()
            defer { temp.cleanUp() }
            let path = try sandbox.file("a.png", "png")
            let binary = sandbox.path("blob.bin")
            try Data([0x00, 0x01]).write(to: URL(fileURLWithPath: binary))
            let cache = LeoFilePreviewCache(root: URL(fileURLWithPath: temp.path("previews")))
            let document = try await LeoEditorDocument.open(
                LeoEditorFileID(host: .local, path: path), access: LeoFileAccessor.local(), policy: .default, cache: cache
            )
            let unsupported = try await LeoEditorDocument.open(
                LeoEditorFileID(host: .local, path: binary), access: LeoFileAccessor.local(), policy: .default, cache: cache
            )
            await document.settlePreview()
            #expect(LeoEditorBanner.current(for: document) == nil)
            #expect(LeoEditorBanner.current(for: unsupported) == nil)

            try FileManager.default.removeItem(atPath: path)
            await document.checkDisk()

            #expect(LeoEditorBanner.current(for: document) == LeoEditorBanner(
                symbol: "trash", message: "“\(LeoSFTPServerText.isolated("a.png"))” was deleted on disk.", actions: []
            ))
            await document.close()
        }
    }
}
