import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The `✦ <agent> · 2m ago` mark (engine spec): at the end of the caret's
/// line while that line is one the agent changed, until it is edited.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LeoAgentAnnotationTests {
    private static let tolerance: CGFloat = 1

    private static func agentChangesLine2(_ fixture: LeoReloadFixture) async throws {
        var lines = LeoReloadFixture.numbered(10)
        lines[2] = "agent wrote line 2\n"
        try await fixture.agentWrites(lines)
    }

    @Test func shownOnCaretLineOnly() async throws {
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(10)) { fixture in
            try await Self.agentChangesLine2(fixture)
            let annotation = fixture.presenter.annotation

            fixture.caret(line: 2, column: 1)
            #expect(annotation.shownText == "✦ Rocket · just now")
            // Absolute: on line 2's row, after its text.
            let fragment = try #require(fixture.rig.fragment(ofLine: 2))
            let origin = fixture.rig.textView.textContainerOrigin
            let row = fragment.layoutFragmentFrame.offsetBy(dx: origin.x, dy: origin.y)
            let textEnd = row.minX + (fragment.textLineFragments.last?.typographicBounds.maxX ?? 0)
            #expect(annotation.frame.midY >= row.minY - Self.tolerance && annotation.frame.midY <= row.maxY + Self.tolerance)
            #expect(annotation.frame.minX >= textEnd)
            #expect(!annotation.isHidden)

            fixture.caret(line: 5)
            #expect(annotation.shownText == nil)
            #expect(annotation.isHidden)
        }
    }

    /// The annotation is never laid out inside an editing transaction (the
    /// 26.2 hang's family): a selection change mid-edit shows it after.
    @Test func selectionChangeMidEditShowsAfterTheEdit() async throws {
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(10)) { fixture in
            try await Self.agentChangesLine2(fixture)
            let annotation = fixture.presenter.annotation
            fixture.caret(line: 5)
            let content = try #require(fixture.rig.textView.textLayoutManager?.textContentManager)
            var shownMidEdit: String?

            content.performEditingTransaction {
                fixture.rig.textView.setSelectedRange(NSRange(location: fixture.rig.start(ofLine: 2) + 1, length: 0))
                shownMidEdit = annotation.shownText
            }

            #expect(shownMidEdit == nil)
            try await until("the annotation shows") { await MainActor.run { annotation.shownText == "✦ Rocket · just now" } }
        }
    }

    @Test func goneAfterEditingLine() async throws {
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(10)) { fixture in
            try await Self.agentChangesLine2(fixture)
            fixture.caret(line: 2, column: 1)
            #expect(fixture.presenter.annotation.shownText != nil)

            // The user types on line 2: it is no longer the agent's.
            let textView = fixture.rig.textView
            textView.insertText("x", replacementRange: textView.selectedRange())
            fixture.rig.layOut()

            #expect(fixture.document.agentEdits.annotations.ranges.isEmpty)
            #expect(fixture.presenter.annotation.shownText == nil)
        }
    }

    @Test func ageAdvancesWithClock() async throws {
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(10)) { fixture in
            try await Self.agentChangesLine2(fixture)
            fixture.caret(line: 2)
            let annotation = fixture.presenter.annotation
            #expect(annotation.shownText == "✦ Rocket · just now")

            try await fixture.clock.waitForSleep(lasting: 59)
            fixture.clock.advance(by: 60)
            try await until("one minute") { await MainActor.run { annotation.shownText == "✦ Rocket · 1m ago" } }
            try await fixture.clock.waitForSleep(lasting: 59)
            fixture.clock.advance(by: 60)
            try await until("two minutes") { await MainActor.run { annotation.shownText == "✦ Rocket · 2m ago" } }
        }
    }
}
