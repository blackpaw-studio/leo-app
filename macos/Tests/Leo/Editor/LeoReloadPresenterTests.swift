import AppKit
import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// 06a: a clean buffer the agent rewrites shows which lines changed (a band
/// that fades over 1.5 s), keeps the caret and the scroll on the same
/// logical line, and says so in a notice with Show Change and Undo Reload.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LeoReloadPresenterTests {
    /// Layout positions are sums of whole-point line heights in floats.
    private static let tolerance: CGFloat = 1

    @Test func highlightBandsOnChangedLinesThenGoneAfter1_5s() async throws {
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(10)) { fixture in
            var lines = LeoReloadFixture.numbered(10)
            lines[2] = "agent 2\n"
            lines[3] = "agent 3\n"
            let storage = try #require(fixture.rig.stack.contentStorage as? LeoEditorContentStorage)

            try await fixture.agentWrites(lines)
            let passesAfterReload = storage.processEditingCalls
            let overlay = fixture.presenter.highlight

            #expect(overlay.bandLines == [2..<4])
            #expect(overlay.opacity == 1)
            // Absolute: the band spans exactly lines 2 and 3 as laid out.
            let band = try #require(overlay.bandFrames.first)
            let origin = fixture.rig.textView.textContainerOrigin
            let top = try #require(fixture.rig.fragment(ofLine: 2)).layoutFragmentFrame.minY + origin.y
            let bottom = try #require(fixture.rig.fragment(ofLine: 3)).layoutFragmentFrame.maxY + origin.y
            #expect(abs(band.minY - top) <= Self.tolerance)
            #expect(abs(band.maxY - bottom) <= Self.tolerance)
            #expect(band.width >= fixture.rig.textView.bounds.width - Self.tolerance)

            try await fixture.clock.waitForSleep(lasting: 0.01)
            fixture.clock.advance(by: 0.75)
            try await until("half faded") { await MainActor.run { abs(overlay.opacity - 0.5) < 0.05 } }
            #expect(overlay.bandLines == [2..<4])
            try await fixture.clock.waitForSleep(lasting: 0.01)
            fixture.clock.advance(by: 0.75)
            try await until("gone") { await MainActor.run { overlay.bandLines.isEmpty } }
            #expect(overlay.bandFrames.isEmpty)
            // The fade never edits the text or re-runs its paragraphs.
            #expect(storage.processEditingCalls == passesAfterReload)
            #expect(fixture.document.text == lines.joined())
        }
    }

    @Test func caretKeepsLogicalLine() async throws {
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(10)) { fixture in
            fixture.caret(line: 5, column: 3)
            var lines = LeoReloadFixture.numbered(10)
            // Line 2 becomes two, and line 8 changes: the one edit spans the caret.
            lines[2] = "agent 2a\nagent 2b\n"
            lines[8] = "agent 8\n"

            try await fixture.agentWrites(lines)

            #expect(fixture.caretLine == 6)
            #expect(fixture.rig.textView.selectedRange() == NSRange(location: fixture.rig.start(ofLine: 6) + 3, length: 0))
        }
    }

    @Test func scrollTopLineKeepsLogicalLine() async throws {
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(300)) { fixture in
            let rig = fixture.rig
            let start = try #require(rig.fragment(ofLine: 150)).layoutFragmentFrame.minY + rig.textView.textContainerOrigin.y
            rig.textView.scroll(NSPoint(x: 0, y: start))
            rig.layOut()
            #expect(rig.visibleFragments.first?.line == 150)
            var lines = LeoReloadFixture.numbered(300)
            lines.insert(contentsOf: (0..<5).map { "inserted \($0)\n" }, at: 10)

            try await fixture.agentWrites(lines)

            #expect(rig.visibleFragments.first?.line == 155)
        }
    }

    @Test func noticeCountAccumulatesInBurst() async throws {
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(10)) { fixture in
            var lines = LeoReloadFixture.numbered(10)
            lines[1] = "agent 1\n"
            try await fixture.agentWrites(lines)
            #expect(fixture.presenter.notice?.changedLines == 1)
            #expect(fixture.presenter.notice?.text == "Rocket changed 1 line")

            lines[4] = "agent 4\n"
            lines[7] = "agent 7\n"
            try await fixture.agentWrites(lines)
            #expect(fixture.presenter.notice?.changedLines == 3)
            #expect(fixture.presenter.notice?.text == "Rocket changed 3 lines")

            // The user's next edit ends the burst: the notice goes, and the
            // next reload counts on its own.
            fixture.document.buffer.replaceUndoably(with: "typed\n" + lines.joined(), actionName: "Typing", isOwnGroup: true)
            #expect(fixture.presenter.notice == nil)
            fixture.document.buffer.undoManager.undo()
            #expect(!fixture.document.isDirty)
            lines[9] = "agent 9\n"
            try await fixture.agentWrites(lines)
            #expect(fixture.presenter.notice?.changedLines == 1)
        }
    }

    /// Acceptance 1: Undo Reload puts the text from before the burst back,
    /// unsaved against the agent's version.
    @Test func undoReloadRestoresAsUnsaved() async throws {
        let original = LeoReloadFixture.numbered(6)
        try await LeoReloadFixture.run(original) { fixture in
            var lines = original
            lines[0] = "agent 0\n"
            try await fixture.agentWrites(lines)
            lines[5] = "agent 5\n"
            try await fixture.agentWrites(lines)
            #expect(fixture.presenter.notice?.canUndo == true)

            fixture.presenter.undoReload()

            #expect(fixture.document.text == original.joined())
            #expect(fixture.document.isDirty)
            #expect(fixture.document.diskState == .inSync)
            #expect(fixture.document.baseText == lines.joined())
            #expect(fixture.presenter.notice == nil)
        }
    }

    /// A rewrite of the same bytes (a formatter, an agent saving again) is
    /// no reload: no report and no notice of its own, and Undo Reload still
    /// takes back the last real one.
    @Test func identicalRewriteIsNoReload() async throws {
        let original = LeoReloadFixture.numbered(4)
        try await LeoReloadFixture.run(original) { fixture in
            var lines = original
            lines[1] = "agent 1\n"
            try await fixture.agentWrites(lines)
            var reports = 0
            let subscription = fixture.document.reloads.sink { _ in reports += 1 }
            defer { subscription.cancel() }

            try fixture.sandbox.file("a.txt", lines.joined())
            // A new version for sure: the same size, so only the time tells.
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: fixture.path)
            let check = await fixture.document.checkDisk()

            #expect(check == .unchanged)
            #expect(reports == 0)
            #expect(fixture.presenter.notice?.changedLines == 1)
            #expect(fixture.document.diskState == .inSync)
            #expect(!fixture.document.isDirty)
            fixture.presenter.undoReload()
            #expect(fixture.document.text == original.joined())
        }
    }

    /// The same rewrite with no reload before it shows nothing.
    @Test func identicalRewriteShowsNoNotice() async throws {
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(4)) { fixture in
            try fixture.sandbox.file("a.txt", LeoReloadFixture.numbered(4).joined())
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: fixture.path)

            #expect(await fixture.document.checkDisk() == .unchanged)
            #expect(fixture.presenter.notice == nil)
            #expect(!fixture.document.isDirty)
        }
    }

    @Test func hugeFileNoticeOnly() async throws {
        let policy = LeoEditorContentPolicy(editableLimit: 10, readLimit: 1000)
        try await LeoReloadFixture.run(["0123456789\n", "abc\n"], policy: policy) { fixture in
            fixture.caret(line: 1, column: 2)

            try await fixture.agentWrites(["0123456789\n", "ABC\n", "def\n"])

            let notice = try #require(fixture.presenter.notice)
            #expect(notice.changedLines == nil)
            #expect(notice.text == "Rocket changed this file")
            #expect(!notice.canShowChange)
            #expect(!notice.canUndo)
            #expect(fixture.presenter.highlight.bandLines.isEmpty)
            #expect(fixture.document.agentEdits.annotations.ranges.isEmpty)
            #expect(fixture.presenter.annotation.shownText == nil)
            // No diff: the caret keeps its line number.
            #expect(fixture.caretLine == 1)
        }
    }
}
